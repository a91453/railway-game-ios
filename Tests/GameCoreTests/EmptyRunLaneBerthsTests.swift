import Foundation
@testable import GameCore
import XCTest

/// Decision 1398: three things an empty run read too coarsely.
///
/// 1. LANE-BLIND-EMPTY-RUN-BERTHS: on a line with lanes (decision 1304) an
///    empty run to a stop keeps to the platforms of the lane of the run it
///    is for, not to both lanes' read as one.
/// 2. OWN-DEPARTURE-EDGE-ONLY: the ways tried for an empty run are to its
///    own platforms, one by one, not to the edges they lie on.
/// 3. ENDS-WITH-ROOM-COMING-INCONSISTENT: an end's room for a train run
///    empty to it leaves out the trains on their way that are kept to
///    berths none of which is its own, as a depot's pull-out has counted
///    since decision 1286.
///
/// On ``QuadTrackLaneTests``'s four tracks, the fast pair outside: row 0
/// the fast trains east, row 1 the stopping trains east, row 2 the stopping
/// trains west, row 3 the fast trains west. Main calls at A, B, C and D
/// with a stopping and a fast run each way; each lane names its pair's
/// platforms at A, B and D as a list (decision 740), so read as one the
/// lists name every platform there and keep an empty run to none.
///
/// Nothing here is played: every answer is asked of a world as it stands,
/// with the trains on their way given their calls by hand.
final class EmptyRunLaneBerthsTests: XCTestCase {
    private typealias Quad = QuadTrackLaneTests

    // MARK: - The line

    /// ``QuadTrackLaneTests``'s two runs east (the stopping one from A at
    /// 00:10, the fast one at 00:13) and two back from D: the stopping one
    /// at 00:40, the fast one, passing C, at 00:43.
    private static func runs(localLane: RunLane? = .local, expressLane: RunLane? = .express) -> [LineRun] {
        Quad.runs(localLane: localLane, expressLane: expressLane) + [
            LineRun(from: 3, to: 0, times: [
                LineRunTime(arrival: 2_400, departure: 2_400), LineRunTime(arrival: 2_700, departure: 2_760),
                LineRunTime(arrival: 3_060, departure: 3_120), LineRunTime(arrival: 3_420, departure: 3_420),
            ], lane: localLane),
            LineRun(from: 3, to: 0, times: [
                LineRunTime(arrival: 2_580, departure: 2_580), LineRunTime(arrival: 2_880, departure: 2_940), LineRunTime(arrival: 3_300, departure: 3_300),
            ], passes: [2], lane: expressLane),
        ]
    }

    /// Each lane's lists: the fast trains' platforms the outer pair (rows 0
    /// and 3), the stopping trains' the inner pair (rows 1 and 2). The legs
    /// both lanes drive, between A and B, name a list for each lane; the
    /// legs only one lane's runs drive (the fast run's past C, the stopping
    /// run's to and from C) name one of no lane, or one platform. Without
    /// `intoA`, no list leads into A.
    private static func lists(intoA: Bool = true) -> [LineRoutePreference] {
        func p(_ station: StationID, _ row: Int) -> TrackPlatform { Quad.platform(station, row: row) }
        var lists = [
            LineRoutePreference(from: 0, to: 1, platform: p(Quad.b, 0), alternates: [p(Quad.b, 3)], lane: .express),
            LineRoutePreference(from: 0, to: 1, platform: p(Quad.b, 1), alternates: [p(Quad.b, 2)], lane: .local),
            LineRoutePreference(from: 1, to: 3, platform: p(Quad.d, 0), alternates: [p(Quad.d, 3)]),
            LineRoutePreference(from: 1, to: 2, platform: p(Quad.c, 1), lane: .local),
            LineRoutePreference(from: 2, to: 3, platform: p(Quad.d, 1), alternates: [p(Quad.d, 2)]),
            LineRoutePreference(from: 3, to: 1, platform: p(Quad.b, 3), alternates: [p(Quad.b, 0)], lane: .express),
            LineRoutePreference(from: 3, to: 2, platform: p(Quad.c, 2)),
            LineRoutePreference(from: 2, to: 1, platform: p(Quad.b, 2), alternates: [p(Quad.b, 1)], lane: .local),
        ]
        if intoA {
            lists += [
                LineRoutePreference(from: 1, to: 0, platform: p(Quad.a, 3), alternates: [p(Quad.a, 0)], lane: .express),
                LineRoutePreference(from: 1, to: 0, platform: p(Quad.a, 2), alternates: [p(Quad.a, 1)], lane: .local),
            ]
        }
        return lists
    }

    /// Lists of no lane, as a line had before decision 1304: the inner
    /// pair's platforms at A, B and D.
    private static func plainLists() -> [LineRoutePreference] {
        func p(_ station: StationID, _ row: Int) -> TrackPlatform { Quad.platform(station, row: row) }
        return [
            LineRoutePreference(from: 0, to: 1, platform: p(Quad.b, 1), alternates: [p(Quad.b, 2)]),
            LineRoutePreference(from: 1, to: 2, platform: p(Quad.c, 1)),
            LineRoutePreference(from: 2, to: 3, platform: p(Quad.d, 1), alternates: [p(Quad.d, 2)]),
            LineRoutePreference(from: 3, to: 2, platform: p(Quad.c, 2)),
            LineRoutePreference(from: 2, to: 1, platform: p(Quad.b, 2), alternates: [p(Quad.b, 1)]),
            LineRoutePreference(from: 1, to: 0, platform: p(Quad.a, 2), alternates: [p(Quad.a, 1)]),
        ]
    }

    /// The four tracks at 00:00 with Main, its runs and its lists, and no
    /// train.
    private func makeWorld(runs: [LineRun]? = nil, lists: [LineRoutePreference]? = nil) throws -> GameWorld {
        var world = try Quad.network(expressOuter: true, keepLeft: true)
        _ = try world.createLine(named: "Main", stops: [Quad.a, Quad.b, Quad.c, Quad.d])
        try world.setLineServiceWindow(Quad.main, to: .allDay)
        try world.setLineRuns(Quad.main, to: runs ?? Self.runs())
        try world.setLineRoutePreferences(Quad.main, to: lists ?? Self.lists())
        return world
    }

    /// A train standing on row `row`'s edge `index`, its head `offset`
    /// along it, facing east; of `line`, or of none.
    @discardableResult
    private func stand(_ name: String, in world: inout GameWorld, row: Int, edge index: Int, at offset: Int64, on line: LineID? = Quad.main) throws -> TrainID {
        let id = try world.purchaseTrain(named: name).id
        try world.placeTrain(id, at: .onEdge(Quad.forward(row, index), offset: offset))
        try world.setTrainContinuation(id, along: [], stoppingAt: offset)
        try world.setTrainMovementRate(id, to: 1_024)
        if let line { try world.assignTrain(id, to: line) }
        return id
    }

    /// Train `id` as on its way to the last of `stations`, due there at
    /// `second`: an empty run when `empty`, otherwise a service. Where it
    /// stands is left as it was; nothing here reads its way.
    private func send(_ id: TrainID, in world: inout GameWorld, calling stations: [StationID], arrivingAt second: Int64, empty: Bool) throws {
        let index = try XCTUnwrap(world.trains.firstIndex { $0.id == id })
        let last = stations.count - 1
        world.trains[index].timetable = stations.enumerated().map { place, station -> ScheduledStop in
            let time = GameTime(seconds: place == last ? second : 0)
            return ScheduledStop(station: station, arrival: time, departure: time)
        }
        world.trains[index].execution = .travellingToStop(last)
        world.trains[index].isDeadheading = empty
    }

    /// The lane of the run train `id`'s empty run to `station` is for.
    private func lane(of id: TrainID, to station: StationID, in world: GameWorld) throws -> RunLane? {
        let train = try XCTUnwrap(world.train(id: id)), line = try XCTUnwrap(world.line(id: Quad.main))
        var memo = GameWorld.PathMemo()
        return world.emptyRunLane(of: train, on: line, to: station, memo: &memo)
    }

    /// The edges `berths` lie on.
    private func edges(_ berths: Set<GameWorld.Berth>?) -> Set<TrackEdgeID>? {
        berths.map { Set($0.map(\.traversal.edge)) }
    }

    /// The edges of `station`'s platforms on `rows`.
    private func tracks(of station: StationID, rows: Int...) -> Set<TrackEdgeID>? {
        Set(rows.map { Quad.platform(station, row: $0).edge })
    }

    // MARK: - 1. A lane's own berths

    /// Read as one, the two lanes' lists name every platform of A, B and
    /// D, so an empty run was kept to none of them. For a run of a lane,
    /// only that lane's pair: at B from the lists of each lane, at D and A
    /// also where the list is of no lane and only that lane's runs drive
    /// the leg.
    func testALanesEmptyRunsKeepToItsOwnPlatforms() throws {
        let world = try makeWorld()
        let line = try XCTUnwrap(world.line(id: Quad.main))
        var memo = GameWorld.PathMemo()
        for station in [Quad.a, Quad.b, Quad.d] {
            XCTAssertNil(world.ownBerths(of: line, at: station, length: 0, memo: &memo), "\(station): with no lane, every platform is named, as before")
            let express = world.ownBerths(of: line, at: station, length: 0, lane: .express, memo: &memo)
            let local = world.ownBerths(of: line, at: station, length: 0, lane: .local, memo: &memo)
            XCTAssertEqual(edges(express), tracks(of: station, rows: 0, 3), "\(station): the fast trains' pair")
            XCTAssertEqual(edges(local), tracks(of: station, rows: 1, 2), "\(station): the stopping trains' pair")
            // Either way along each platform.
            XCTAssertEqual(express?.count, 4, "\(station)")
            XCTAssertEqual(local?.count, 4, "\(station)")
            // Kept, and given again the same.
            XCTAssertEqual(world.ownBerths(of: line, at: station, length: 0, lane: .express, memo: &memo), express, "\(station)")
            XCTAssertNil(world.ownBerths(of: line, at: station, length: 0, memo: &memo), "\(station): the lanes' answers do not take the place of the line's")
        }
        // C: no list leads into it, and every way on from either of its
        // platforms reaches a listed platform; the fast runs do not call.
        for lane in [RunLane?.none, .local, .express] {
            XCTAssertNil(world.ownBerths(of: line, at: Quad.c, length: 0, lane: lane, memo: &memo), "C, \(String(describing: lane))")
        }
        // No station of the line.
        XCTAssertNil(world.ownBerths(of: line, at: StationID(rawValue: 99), length: 0, lane: .express, memo: &memo))
    }

    /// The preferences a lane's runs take: on the legs its runs drive, its
    /// lane's, or the leg's of no lane where it names none for the lane;
    /// never the other lane's, nor a leg's only the other lane's runs
    /// drive.
    func testThePreferencesALanesRunsTake() throws {
        let world = try makeWorld()
        let line = try XCTUnwrap(world.line(id: Quad.main))
        XCTAssertEqual(GameWorld.preferences(line.routePreferences, of: line, takenBy: .express).map(\.leg), [
            .init(from: 0, to: 1, lane: .express), .init(from: 1, to: 3, lane: nil), .init(from: 3, to: 1, lane: .express), .init(from: 1, to: 0, lane: .express),
        ])
        XCTAssertEqual(GameWorld.preferences(line.routePreferences, of: line, takenBy: .local).map(\.leg), [
            .init(from: 0, to: 1, lane: .local), .init(from: 1, to: 2, lane: .local), .init(from: 2, to: 3, lane: nil),
            .init(from: 3, to: 2, lane: nil), .init(from: 2, to: 1, lane: .local), .init(from: 1, to: 0, lane: .local),
        ])
        // A leg both lanes drive with one preference of no lane: both take it.
        let shared = LineRoutePreference(from: 0, to: 1, platform: Quad.platform(Quad.b, row: 1), alternates: [Quad.platform(Quad.b, row: 2)])
        for lane in [RunLane.local, .express] {
            XCTAssertEqual(GameWorld.preferences([shared], of: line, takenBy: lane), [shared], "\(lane)")
        }
        // With no run of the lane, none.
        let unlaned = try XCTUnwrap(makeWorld(runs: Self.runs(localLane: nil, expressLane: nil), lists: Self.plainLists()).line(id: Quad.main))
        XCTAssertEqual(GameWorld.preferences(unlaned.routePreferences, of: unlaned, takenBy: .express), [])
    }

    /// Where no list leads into a stop (rule 2 of decision 1286), a lane's
    /// empty run keeps to the berths with a way on to a platform its own
    /// lane's list of the leg on names. From A the eastbound pair crosses
    /// over either way, row 2 reaches only B's row 2 and row 3 only B's
    /// row 3: for the fast trains (B's rows 0 and 3) every track of A but
    /// row 2, for the stopping trains (rows 1 and 2) every track but row
    /// 3; read as one, every track.
    func testAtAStopNoListLeadsIntoALaneReadsItsOwnLegsOn() throws {
        let world = try makeWorld(lists: Self.lists(intoA: false))
        let line = try XCTUnwrap(world.line(id: Quad.main))
        var memo = GameWorld.PathMemo()
        XCTAssertNil(world.ownBerths(of: line, at: Quad.a, length: 0, memo: &memo), "with no lane, as before")
        let express = world.ownBerths(of: line, at: Quad.a, length: 0, lane: .express, memo: &memo)
        let local = world.ownBerths(of: line, at: Quad.a, length: 0, lane: .local, memo: &memo)
        XCTAssertEqual(edges(express), tracks(of: Quad.a, rows: 0, 1, 3))
        XCTAssertEqual(edges(local), tracks(of: Quad.a, rows: 0, 1, 2))
        XCTAssertEqual(express?.count, 6)
        XCTAssertEqual(local?.count, 6)
    }

    // MARK: - The lane of an empty run

    /// An empty run is for the first run still to leave the stop that no
    /// train of the line ahead of it takes.
    func testAnEmptyRunIsForTheFirstRunNoTrainAheadOfItTakes() throws {
        var world = try makeWorld()
        let first = try stand("U1", in: &world, row: 0, edge: 3, at: 8_192)
        let second = try stand("U2", in: &world, row: 3, edge: 3, at: 8_192)
        // Neither sent yet: either alone would be for the first run from
        // A, the stopping one at 00:10, and from D the stopping one too.
        for id in [first, second] {
            XCTAssertEqual(try lane(of: id, to: Quad.a, in: world), .local)
            XCTAssertEqual(try lane(of: id, to: Quad.d, in: world), .local)
            // No run leaves B or C, and 99 is no stop of the line.
            XCTAssertNil(try lane(of: id, to: Quad.b, in: world))
            XCTAssertNil(try lane(of: id, to: Quad.c, in: world))
            XCTAssertNil(try lane(of: id, to: StationID(rawValue: 99), in: world))
        }
        // The first sent to A: it is for the stopping run, and the next
        // train sent would be for the fast run at 00:13.
        try send(first, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 300, empty: true)
        XCTAssertEqual(try lane(of: first, to: Quad.a, in: world), .local)
        XCTAssertEqual(try lane(of: second, to: Quad.a, in: world), .express)
        XCTAssertEqual(try lane(of: second, to: Quad.d, in: world), .local, "nothing is on its way to D")
        // Both on their way: the one due in first has the first run.
        try send(second, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 240, empty: true)
        XCTAssertEqual(try lane(of: second, to: Quad.a, in: world), .local)
        XCTAssertEqual(try lane(of: first, to: Quad.a, in: world), .express)
        // Due in together: by number.
        try send(second, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 300, empty: true)
        XCTAssertEqual(try lane(of: first, to: Quad.a, in: world), .local)
        XCTAssertEqual(try lane(of: second, to: Quad.a, in: world), .express)
    }

    /// A service that ends at the stop by a run's start takes it, as the
    /// dispatcher counts it; one due in later does not. A train waiting
    /// there takes the first run.
    func testServicesEndingThereAndTrainsWaitingThereComeFirst() throws {
        var world = try makeWorld()
        let service = try stand("S", in: &world, row: 0, edge: 3, at: 8_192)
        let unsent = try stand("U", in: &world, row: 3, edge: 3, at: 8_192)
        // In by 00:08: it takes the stopping run at 00:10.
        try send(service, in: &world, calling: [Quad.d, Quad.b, Quad.a], arrivingAt: 500, empty: false)
        XCTAssertEqual(try lane(of: unsent, to: Quad.a, in: world), .express)
        // In at 00:11: too late for the stopping run, which is the next
        // train's; it would take the fast run.
        try send(service, in: &world, calling: [Quad.d, Quad.b, Quad.a], arrivingAt: 700, empty: false)
        XCTAssertEqual(try lane(of: unsent, to: Quad.a, in: world), .local)

        // A train of the line standing at A with no service.
        var waiting = try makeWorld()
        try stand("W", in: &waiting, row: 1, edge: 0, at: 3_072)
        let other = try stand("U", in: &waiting, row: 3, edge: 3, at: 8_192)
        XCTAssertEqual(try lane(of: other, to: Quad.a, in: waiting), .express, "the stopping run is the waiting train's")
        XCTAssertEqual(try lane(of: other, to: Quad.d, in: waiting), .local)
    }

    /// The berths of a train's empty run are its run's lane's, and change
    /// with the run it is for; the answers of one memo stay right as the
    /// trains move, as they are kept by lane.
    func testAnEmptyRunKeepsToTheBerthsOfTheLaneOfItsRun() throws {
        var world = try makeWorld()
        let first = try stand("U1", in: &world, row: 0, edge: 3, at: 8_192)
        let second = try stand("U2", in: &world, row: 3, edge: 3, at: 8_192)
        var memo = GameWorld.PathMemo()
        for id in [first, second] {
            let train = try XCTUnwrap(world.train(id: id))
            XCTAssertEqual(edges(world.ownBerths(of: train, at: Quad.a, memo: &memo)), tracks(of: Quad.a, rows: 1, 2), "for the stopping run")
            XCTAssertEqual(edges(world.ownBerths(of: train, at: Quad.d, memo: &memo)), tracks(of: Quad.d, rows: 1, 2))
            // No run leaves B: for no run, so read as one, as before.
            XCTAssertNil(world.ownBerths(of: train, at: Quad.b, memo: &memo))
            XCTAssertNil(world.ownBerths(of: train, at: Quad.c, memo: &memo))
        }
        try send(first, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 300, empty: true)
        let sent = try XCTUnwrap(world.train(id: first)), next = try XCTUnwrap(world.train(id: second))
        XCTAssertEqual(edges(world.ownBerths(of: sent, at: Quad.a, memo: &memo)), tracks(of: Quad.a, rows: 1, 2), "still for the stopping run")
        XCTAssertEqual(edges(world.ownBerths(of: next, at: Quad.a, memo: &memo)), tracks(of: Quad.a, rows: 0, 3), "now for the fast run")
    }

    // MARK: - Without lanes, as before

    /// A line without lanes is read as it was: no empty run of it is for
    /// a lane, a lane asked of it gives the line's berths, and a train's
    /// berths are the line's whatever is on its way.
    func testALineWithoutLanesIsReadAsBefore() throws {
        var world = try makeWorld(runs: Self.runs(localLane: nil, expressLane: nil), lists: Self.plainLists())
        let first = try stand("U1", in: &world, row: 0, edge: 3, at: 8_192)
        let second = try stand("U2", in: &world, row: 3, edge: 3, at: 8_192)
        try send(first, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 300, empty: true)
        let line = try XCTUnwrap(world.line(id: Quad.main))
        var memo = GameWorld.PathMemo()
        XCTAssertFalse(world.hasLanes(line, memo: &memo))
        for station in [Quad.a, Quad.b, Quad.d] {
            let whole = world.ownBerths(of: line, at: station, length: 0, memo: &memo)
            XCTAssertEqual(edges(whole), tracks(of: station, rows: 1, 2), "\(station)")
            for id in [first, second] {
                XCTAssertNil(try lane(of: id, to: station, in: world), "\(station)")
                let train = try XCTUnwrap(world.train(id: id))
                XCTAssertEqual(world.ownBerths(of: train, at: station, memo: &memo), whole, "\(station)")
            }
            // A lane narrows the line's berths and never adds to them:
            // with no run of the lane, the line's.
            for lane in [RunLane.local, .express] {
                XCTAssertEqual(world.ownBerths(of: line, at: station, length: 0, lane: lane, memo: &memo), whole, "\(station), \(lane)")
            }
        }
    }

    /// A run of no lane on a line with lanes: the empty run for it is for
    /// no lane and is read as before; the one for the fast run after it
    /// keeps to the fast trains' platforms.
    func testAnEmptyRunForARunOfNoLaneIsReadAsBefore() throws {
        var world = try makeWorld(runs: Self.runs(localLane: nil))
        let first = try stand("U1", in: &world, row: 0, edge: 3, at: 8_192)
        let second = try stand("U2", in: &world, row: 3, edge: 3, at: 8_192)
        let line = try XCTUnwrap(world.line(id: Quad.main))
        var memo = GameWorld.PathMemo()
        XCTAssertTrue(world.hasLanes(line, memo: &memo))
        XCTAssertNil(try lane(of: first, to: Quad.a, in: world), "the first run from A has no lane")
        let unsent = try XCTUnwrap(world.train(id: first))
        XCTAssertNil(world.ownBerths(of: unsent, at: Quad.a, memo: &memo))
        try send(first, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 300, empty: true)
        XCTAssertNil(try lane(of: first, to: Quad.a, in: world))
        XCTAssertEqual(try lane(of: second, to: Quad.a, in: world), .express)
        let next = try XCTUnwrap(world.train(id: second))
        XCTAssertEqual(edges(world.ownBerths(of: next, at: Quad.a, memo: &memo)), tracks(of: Quad.a, rows: 0, 3))
    }

    // MARK: - 2. The ways tried, by platform

    private struct Yard {
        var world: GameWorld
        let station: StationID
        let train: TrainID
        /// Along row 1's long edge between A and B: `near` from 1,024 to
        /// 3,072 and `far` from 9,216 to 11,264; `other` beside `far` on
        /// row 0's.
        let near: TrackPlatform
        let far: TrackPlatform
        let other: TrackPlatform
    }

    /// A station Y with two platforms along one edge and a third on the
    /// track beside it, a line from A to Y with a train at A's row 1, and
    /// its list for the leg: `far` then `other` (so `near`, on `far`'s
    /// edge, is none of its own), or with `ownNear` `near` then `far` (two
    /// of its own on one edge).
    private func makeYard(ownNear: Bool) throws -> Yard {
        var world = try Quad.network(expressOuter: true, keepLeft: true)
        let station = try world.buildStation(named: "Y", at: PlanPoint(x: 21_504, y: 8_192)).id
        let near = TrackPlatform(station: station, edge: Quad.edge(1, 3), start: 1_024, end: 3_072)
        let far = TrackPlatform(station: station, edge: Quad.edge(1, 3), start: 9_216, end: 11_264)
        let other = TrackPlatform(station: station, edge: Quad.edge(0, 3), start: 9_216, end: 11_264)
        for platform in [near, far, other] {
            try world.addTrackPlatform(station, on: platform.edge, from: platform.start, to: platform.end)
        }
        let line = try world.createLine(named: "Yard", stops: [Quad.a, station]).id
        try world.setLineRuns(line, to: [
            LineRun(from: 0, to: 1, times: [LineRunTime(arrival: 82_800, departure: 82_800), LineRunTime(arrival: 83_400, departure: 83_400)]),
        ])
        try world.setLineRoutePreferences(line, to: [
            LineRoutePreference(from: 0, to: 1, platform: ownNear ? near : far, alternates: [ownNear ? far : other]),
        ])
        let train = try stand("T", in: &world, row: 1, edge: 0, at: 3_072, on: line)
        return Yard(world: world, station: station, train: train, near: near, far: far, other: other)
    }

    /// `yard`'s train as an empty run setting off from A along row 1 for
    /// `platform`, one of the two on row 1's long edge.
    private func emptyRun(in yard: Yard, boundFor platform: TrackPlatform) throws -> Train {
        var train = try XCTUnwrap(yard.world.train(id: yard.train))
        train.timetable = [
            ScheduledStop(station: Quad.a, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 60)),
            ScheduledStop(station: yard.station, arrival: GameTime(seconds: 600), departure: GameTime(seconds: 600)),
        ]
        train.execution = .travellingToStop(1)
        train.isDeadheading = true
        // The rest of A's edge, two edges of 4,096 and on to the platform's end.
        let path = TrainPath(traversals: (1...3).map { Quad.forward(1, $0) }, end: platform.end, distance: 9_216 + platform.end)
        yard.world.follow(path, &train)
        return train
    }

    /// The berth a train's way ends at: where it stands with no way, its
    /// last edge as far as its path goes, the end of that edge when the
    /// path runs it out; none for a way that cannot be followed or a train
    /// off the track.
    func testTheBerthATrainsWayEndsAt() throws {
        let yard = try makeYard(ownNear: false)
        let standing = try XCTUnwrap(yard.world.train(id: yard.train))
        XCTAssertEqual(yard.world.berthBound(for: standing), GameWorld.Berth(traversal: Quad.forward(1, 0), offset: 3_072))
        let toNear = try emptyRun(in: yard, boundFor: yard.near), toFar = try emptyRun(in: yard, boundFor: yard.far)
        XCTAssertEqual(yard.world.berthBound(for: toNear), GameWorld.Berth(traversal: Quad.forward(1, 3), offset: 3_072))
        XCTAssertEqual(yard.world.berthBound(for: toFar), GameWorld.Berth(traversal: Quad.forward(1, 3), offset: 11_264))
        var toTheEnd = standing
        yard.world.follow(TrainPath(traversals: [Quad.forward(1, 1)], end: nil, distance: 5_120), &toTheEnd)
        XCTAssertEqual(yard.world.berthBound(for: toTheEnd), GameWorld.Berth(traversal: Quad.forward(1, 1), offset: 4_096))
        // Row 3 does not follow on from row 1.
        var broken = standing
        yard.world.follow(TrainPath(traversals: [Quad.forward(3, 5)], end: 1_024, distance: 2_048), &broken)
        XCTAssertNil(yard.world.berthBound(for: broken))
        var unplaced = standing
        unplaced.position = nil
        XCTAssertNil(yard.world.berthBound(for: unplaced))
    }

    /// Bound for a platform that is none of its own on an edge that holds
    /// one of its own: its way counted as one to its own berths, and it
    /// went there. Now it is not tried as it stands; each of its own
    /// platforms is, in the station's order.
    func testAWayToAnotherPlatformOnAnOwnPlatformsEdgeIsNotItsOwn() throws {
        let yard = try makeYard(ownNear: false)
        let line = try XCTUnwrap(yard.world.lines.first)
        var memo = GameWorld.PathMemo()
        XCTAssertEqual(yard.world.ownBerths(of: line, at: yard.station, length: 0, memo: &memo)?.count, 4, "far and other, either way; not near")
        let astray = try emptyRun(in: yard, boundFor: yard.near)
        let tried = try XCTUnwrap(yard.world.ownDepartures(of: astray, stop: 1, cycle: 0, memo: &memo))
        XCTAssertEqual(tried.map { $0.movement.edges.last }, [yard.other.edge, yard.far.edge], "other, then far: never as it was bound")
        XCTAssertEqual(tried.map(\.movement.end), [yard.other.end, yard.far.end])
        // Bound for its own: as it is first, then its other platform.
        let right = try emptyRun(in: yard, boundFor: yard.far)
        let kept = try XCTUnwrap(yard.world.ownDepartures(of: right, stop: 1, cycle: 0, memo: &memo))
        XCTAssertEqual(kept.first, right)
        XCTAssertEqual(kept.map { $0.movement.edges.last }, [yard.far.edge, yard.other.edge])
        XCTAssertEqual(kept.map(\.movement.end), [yard.far.end, yard.other.end])
        // Not an empty run: none.
        var service = right
        service.isDeadheading = false
        XCTAssertNil(yard.world.ownDepartures(of: service, stop: 1, cycle: 0, memo: &memo))
    }

    /// Two of its own platforms along one edge: the edge was tried once,
    /// so bound for one it never tried the other. Now both are tried.
    func testBothOwnPlatformsAlongOneEdgeAreTried() throws {
        let yard = try makeYard(ownNear: true)
        var memo = GameWorld.PathMemo()
        let toNear = try emptyRun(in: yard, boundFor: yard.near)
        let fromNear = try XCTUnwrap(yard.world.ownDepartures(of: toNear, stop: 1, cycle: 0, memo: &memo))
        XCTAssertEqual(fromNear.first, toNear)
        XCTAssertEqual(fromNear.map { $0.movement.edges.last }, [yard.near.edge, yard.far.edge])
        XCTAssertEqual(fromNear.map(\.movement.end), [yard.near.end, yard.far.end], "near, where it is bound, then far beyond it")
        let toFar = try emptyRun(in: yard, boundFor: yard.far)
        let fromFar = try XCTUnwrap(yard.world.ownDepartures(of: toFar, stop: 1, cycle: 0, memo: &memo))
        XCTAssertEqual(fromFar.first, toFar)
        XCTAssertEqual(fromFar.map(\.movement.end), [yard.far.end, yard.near.end], "far, where it is bound, then near")
    }

    // MARK: - 3. Room at an end

    /// X stands at B with no run due; D's row 2 is taken, so of the
    /// stopping trains' two tracks there one is free. Two services are on
    /// their way to end at D: the stopping one, whose last leg lists D's
    /// rows 1 and 2, and the fast one, whose last leg lists rows 0 and 3.
    /// The fast one takes none of X's room, so D has room for X; counted
    /// as before, both did, and D looked full with its row 1 empty.
    func testAnEndsRoomLeavesOutAServiceKeptToOtherPlatforms() throws {
        var world = try makeWorld()
        let x = try stand("X", in: &world, row: 1, edge: 4, at: 3_072)
        let stopping = try stand("L", in: &world, row: 3, edge: 3, at: 8_192)
        let fast = try stand("E", in: &world, row: 0, edge: 3, at: 8_192)
        try stand("Parked", in: &world, row: 2, edge: 8, at: 3_072, on: nil)
        try send(stopping, in: &world, calling: [Quad.a, Quad.b, Quad.c, Quad.d], arrivingAt: 1_860, empty: false)
        try send(fast, in: &world, calling: [Quad.a, Quad.b, Quad.d], arrivingAt: 1_620, empty: false)
        let line = try XCTUnwrap(world.line(id: Quad.main)), train = try XCTUnwrap(world.train(id: x))
        let local = try XCTUnwrap(world.train(id: stopping)), express = try XCTUnwrap(world.train(id: fast))
        var memo = GameWorld.PathMemo()
        // Both runs from D today are the services': X would be for
        // tomorrow's first, the stopping one.
        let own = world.ownBerths(of: train, at: Quad.d, memo: &memo)
        XCTAssertEqual(edges(own), tracks(of: Quad.d, rows: 1, 2))
        XCTAssertFalse(world.keepsClear(local, of: own, at: Quad.d, memo: &memo), "its list names X's platforms")
        XCTAssertTrue(world.keepsClear(express, of: own, at: Quad.d, memo: &memo), "its list names none of them")
        XCTAssertFalse(world.keepsClear(express, of: nil, at: Quad.d, memo: &memo), "a train kept to no berths shares the station with every train")
        let fastOwn = world.ownBerths(of: line, at: Quad.d, length: 0, lane: .express, memo: &memo)
        XCTAssertTrue(world.keepsClear(local, of: fastOwn, at: Quad.d, memo: &memo))
        XCTAssertFalse(world.keepsClear(express, of: fastOwn, at: Quad.d, memo: &memo))
        XCTAssertEqual(world.freeEndBerths(Quad.d, for: train, memo: &memo).count, 2, "row 1, either way")
        // A: four free berths of its own and nothing coming. D: two free,
        // one train coming for them.
        XCTAssertEqual(world.endsWithRoom(of: line, besides: Quad.b, for: train, memo: &memo), [Quad.a, Quad.d])
    }

    /// The same with empty runs on their way to A: the first is for the
    /// stopping run and the second for the fast run, kept to the fast
    /// trains' platforms, so it takes none of X's room on the stopping
    /// trains' one free track (A's row 2 is taken).
    func testAnEndsRoomLeavesOutAnEmptyRunOfTheOtherLane() throws {
        var world = try makeWorld()
        let x = try stand("X", in: &world, row: 1, edge: 4, at: 3_072)
        let first = try stand("E1", in: &world, row: 0, edge: 3, at: 8_192)
        let second = try stand("E2", in: &world, row: 3, edge: 3, at: 8_192)
        try stand("Parked", in: &world, row: 2, edge: 0, at: 3_072, on: nil)
        try send(first, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 300, empty: true)
        try send(second, in: &world, calling: [Quad.b, Quad.a], arrivingAt: 360, empty: true)
        XCTAssertEqual(try lane(of: first, to: Quad.a, in: world), .local)
        XCTAssertEqual(try lane(of: second, to: Quad.a, in: world), .express)
        XCTAssertEqual(try lane(of: x, to: Quad.a, in: world), .local, "today's two runs are theirs: tomorrow's first")
        let line = try XCTUnwrap(world.line(id: Quad.main)), train = try XCTUnwrap(world.train(id: x))
        let stopping = try XCTUnwrap(world.train(id: first)), fast = try XCTUnwrap(world.train(id: second))
        var memo = GameWorld.PathMemo()
        let own = world.ownBerths(of: train, at: Quad.a, memo: &memo)
        XCTAssertEqual(edges(own), tracks(of: Quad.a, rows: 1, 2))
        XCTAssertFalse(world.keepsClear(stopping, of: own, at: Quad.a, memo: &memo))
        XCTAssertTrue(world.keepsClear(fast, of: own, at: Quad.a, memo: &memo))
        // The pull-out's count asks the same of each (decision 1286):
        // neither is waiting in a depot, so it counts none.
        XCTAssertTrue(world.endHasRoom(Quad.a, for: train, memo: &memo))
        // D: four free berths, nothing coming. A: two free, one coming.
        XCTAssertEqual(world.endsWithRoom(of: line, besides: Quad.b, for: train, memo: &memo), [Quad.d, Quad.a], "the end with more room first")
    }

    /// A line with no lists keeps its empty runs to no berths, and every
    /// train on its way to an end counts against its room, as before: A
    /// with one track taken and D with two trains coming have six berths
    /// each, so A, the line's first end, comes first. Were the two not
    /// counted, D would.
    func testWithNoOwnBerthsEveryTrainOnItsWayCountsAsBefore() throws {
        var world = try makeWorld(lists: [])
        let x = try stand("X", in: &world, row: 1, edge: 4, at: 3_072)
        let stopping = try stand("L", in: &world, row: 3, edge: 3, at: 8_192)
        let fast = try stand("E", in: &world, row: 0, edge: 3, at: 8_192)
        try stand("Parked", in: &world, row: 2, edge: 0, at: 3_072, on: nil)
        try send(stopping, in: &world, calling: [Quad.a, Quad.b, Quad.c, Quad.d], arrivingAt: 1_860, empty: false)
        try send(fast, in: &world, calling: [Quad.a, Quad.b, Quad.d], arrivingAt: 1_620, empty: false)
        let line = try XCTUnwrap(world.line(id: Quad.main)), train = try XCTUnwrap(world.train(id: x))
        var memo = GameWorld.PathMemo()
        XCTAssertNil(world.ownBerths(of: train, at: Quad.d, memo: &memo))
        XCTAssertEqual(world.freeEndBerths(Quad.a, for: train, memo: &memo).count, 6)
        XCTAssertEqual(world.freeEndBerths(Quad.d, for: train, memo: &memo).count, 8)
        XCTAssertEqual(world.endsWithRoom(of: line, besides: Quad.b, for: train, memo: &memo), [Quad.a, Quad.d])
    }
}
