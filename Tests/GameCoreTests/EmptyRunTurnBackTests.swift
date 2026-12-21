import Foundation
@testable import GameCore
import XCTest

/// Decision 1701 (EMPTY-RUN-TURNS-AT-STATION): a depot whose lead joins
/// the line at one end only, as real ones do. A train from the other end
/// runs empty to a station past the points, turns round there and runs
/// back in; a train out of the depot for a run from that end the same the
/// other way; one from the end the lead faces runs straight in, as before
/// (``GameWorld/turnBackRun(of:for:to:paths:)``).
///
///   B ──────e1──────── J ──e2── (M) ─────────── n3 ──e3── C
///   D ──e6── K ──e5── k2 ──e4──┘
///
/// The lead (e4) joins at J facing M: out of the depot a train comes to
/// M and C, and only a train heading west past J runs in. B is behind
/// the points.
final class EmptyRunTurnBackTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let line: LineID
        let b: StationID
        let m: StationID
        let c: StationID
        let depot: StationID
        let train: TrainID
    }

    private enum Start { case atB, atC, inDepot }

    /// The world at 10:00 with one train of the line standing at `start`,
    /// the line's `runs`, and, with `depotTaken`, a second train on the
    /// depot's one siding.
    private func makeScene(_ start: Start, runs: [LineRun] = [], blockSections: Bool = true, depotTaken: Bool = false) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
        )
        // Every turnout within 1 in 16 of straight on (see `TrackNodeEnd`).
        let first = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 50_176, y: 8_192))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 178_176, y: 8_192))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 219_136, y: 8_192))
        let k2 = try world.buildTrackNode(at: WorldCoordinate(x: 33_792, y: 7_168))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 17_408, y: 6_144))
        let d = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 6_144))
        try world.buildTrackEdge(from: first, to: j) // e1
        try world.buildTrackEdge(from: j, to: n3)    // e2
        try world.buildTrackEdge(from: n3, to: end)  // e3
        try world.buildTrackEdge(from: k2, to: j)    // e4
        try world.buildTrackEdge(from: k, to: k2)    // e5
        try world.buildTrackEdge(from: k, to: d)     // e6
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 10_240)).id
        try world.addTrackPlatform(b, on: .edge(1), from: 1_024, to: 9_216)
        let m = try world.buildStation(named: "M", at: PlanPoint(x: 80_000, y: 10_240)).id
        try world.addTrackPlatform(m, on: .edge(2), from: 25_600, to: 33_792)
        let c = try world.buildStation(named: "C", at: PlanPoint(x: 214_000, y: 10_240)).id
        let last = try XCTUnwrap(world.trackEdge(.edge(3))?.length)
        try world.addTrackPlatform(c, on: .edge(3), from: last - 10_240, to: last - 2_048)
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 4_096, y: 2_048)).id
        let siding = try XCTUnwrap(world.trackEdge(.edge(6))?.length)
        try world.addTrackPlatform(depot, on: .edge(6), from: siding - 10_240, to: siding - 2_048)
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "L", stops: [b, m, c]).id
        try world.setLineRuns(line, to: runs.isEmpty ? [Self.run(from: 2, to: 0, at: 1_380)] : runs)
        try world.setLineDepots(line, to: [depot])
        func place(_ name: String, at position: TrainPosition) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: position)
            if case .onEdge(_, let offset) = position { try world.setTrainContinuation(id, along: [], stoppingAt: offset) }
            try world.setTrainMovementRate(id, to: 256)
            try world.assignTrain(id, to: line)
            return id
        }
        let train: TrainID
        switch start {
        case .atB: train = try place("T", at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 9_216))
        case .atC: train = try place("T", at: .onEdge(TrackTraversal(edge: .edge(3), direction: .forward), offset: last - 2_048))
        case .inDepot: train = try place("T", at: .onEdge(TrackTraversal(edge: .edge(6), direction: .forward), offset: siding - 2_048))
        }
        if depotTaken {
            // Decision 1725: the siding holds three of these trains, one
            // behind another, and is full with three.
            XCTAssertEqual(world.depotStablingCapacity(depot, length: 1_024), 3)
            for slot in 0..<3 {
                _ = try place("U\(slot)", at: .onEdge(TrackTraversal(edge: .edge(6), direction: .forward), offset: siding - 2_048 - Int64(slot) * (1_024 + GameWorld.tandemGap)))
            }
        }
        try world.setTrafficControl(true)
        world.setBlockSections(blockSections)
        return Scene(world: world, line: line, b: b, m: m, c: c, depot: depot, train: train)
    }

    /// A run from stop `from` to stop `to` leaving at `minute`, a quarter
    /// of an hour a stop.
    private static func run(from: Int, to: Int, at minute: Int64) -> LineRun {
        let calls = abs(to - from)
        return LineRun(from: from, to: to, times: (0...calls).map {
            LineRunTime(arrival: (minute + Int64($0) * 15) * 60, departure: (minute + Int64($0) * 15) * 60)
        })
    }

    /// Where the train's empty runs went, each as `from>to`, with `!`
    /// where the run turns back, and where it stood at the end, playing
    /// `minutes`.
    private func play(_ scene: inout Scene, minutes: Int = 120) throws -> (runs: [String], at: [StationID]) {
        var runs: [String] = []
        var last: [ScheduledStop] = []
        func name(_ id: StationID) -> String { scene.world.station(id: id)?.name ?? "?" }
        for _ in 0..<minutes {
            try scene.world.advance(ticks: 1)
            let train = try XCTUnwrap(scene.world.train(id: scene.train))
            if train.isDeadheading, train.timetable != last, train.timetable.count == 2 {
                last = train.timetable
                runs.append("\(name(train.timetable[0].station))>\(name(train.timetable[1].station))\(train.timetable[1].reverses ? "!" : "")")
            }
        }
        return (runs, scene.world.stationsStoppedAt(by: scene.train))
    }

    // MARK: - The way there

    /// From B no way leads into the depot, as the train stands or turned
    /// round; the run that turns back is to M, bound for the depot.
    func testNoWayLeadsInFromBehindThePoints() throws {
        let scene = try makeScene(.atB)
        let world = scene.world
        let line = try XCTUnwrap(world.line(id: scene.line))
        let train = try XCTUnwrap(world.train(id: scene.train))
        XCTAssertNil(world.emptyRun(of: line, for: train, to: [scene.depot]), "no empty run reaches the depot from B")
        var paths = GameWorld.PathMemo()
        let run = try XCTUnwrap(world.turnBackRun(of: line, for: train, to: [scene.depot], paths: &paths)?.deadhead)
        XCTAssertEqual(run.from, scene.b)
        XCTAssertEqual(run.to, scene.m)
        XCTAssertEqual(run.bound, scene.depot)
        XCTAssertTrue(run.turnsBack)
        XCTAssertGreaterThan(run.onward, ServiceDwell.terminalMinimum, "the way on from M into the depot takes time too")
        // From C the depot is straight ahead: nothing turns back.
        let near = try makeScene(.atC)
        let straight = try XCTUnwrap(near.world.emptyRun(of: try XCTUnwrap(near.world.line(id: near.line)), for: try XCTUnwrap(near.world.train(id: near.train)), to: [near.depot])?.deadhead)
        XCTAssertEqual(straight.to, near.depot)
        XCTAssertFalse(straight.turnsBack)
        XCTAssertEqual(straight.onward, 0)
        XCTAssertNil(straight.bound)
    }

    // MARK: - Into the depot

    /// A train with no run to take at B, behind the points, runs empty to
    /// M, turns round there and runs into the depot, with and without
    /// block sections.
    func testATrainFromBehindThePointsTurnsBackIntoTheDepot() throws {
        for blockSections in [true, false] {
            var scene = try makeScene(.atB, blockSections: blockSections)
            let played = try play(&scene)
            XCTAssertEqual(played.runs, ["B>M!", "M>Depot"], "block sections \(blockSections)")
            XCTAssertEqual(played.at, [scene.depot], "block sections \(blockSections)")
            XCTAssertTrue(scene.world.deadlockedTrains().isEmpty)
            XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
        }
    }

    /// From C, on the side the lead faces, it runs straight in as before.
    func testATrainFromTheSideTheLeadFacesRunsStraightIn() throws {
        var scene = try makeScene(.atC)
        let played = try play(&scene)
        XCTAssertEqual(played.runs, ["C>Depot"])
        XCTAssertEqual(played.at, [scene.depot])
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// With the depot's one siding full it stays at B (decision 280): it
    /// is not sent to stand at M for a siding that is not there.
    func testItStaysWhereItIsWhileTheDepotIsFull() throws {
        var scene = try makeScene(.atB, depotTaken: true)
        let played = try play(&scene)
        XCTAssertEqual(played.runs, [])
        XCTAssertEqual(played.at, [scene.b])
    }

    // MARK: - Out of the depot

    /// A run leaves B at 11:30. The train in the depot has no way to B:
    /// it runs empty to M, turns round, runs on to B and takes the run
    /// from there on time.
    func testATrainOutOfTheDepotTurnsBackForARunFromBehindThePoints() throws {
        for blockSections in [true, false] {
            var scene = try makeScene(.inDepot, runs: [Self.run(from: 0, to: 2, at: 690)], blockSections: blockSections)
            let line = try XCTUnwrap(scene.world.line(id: scene.line))
            XCTAssertNil(scene.world.emptyRun(of: line, for: try XCTUnwrap(scene.world.train(id: scene.train)), to: [scene.b]))
            var runs: [String] = []
            var last: [ScheduledStop] = []
            var leftB: Int64?
            for _ in 0..<110 {
                try scene.world.advance(ticks: 1)
                let train = try XCTUnwrap(scene.world.train(id: scene.train))
                if train.isDeadheading, train.timetable != last {
                    last = train.timetable
                    runs.append(train.timetable.map { scene.world.station(id: $0.station)?.name ?? "?" }.joined(separator: ">"))
                }
                if leftB == nil, !train.isDeadheading, train.timetable.first?.station == scene.b, case .travellingToStop? = train.execution {
                    leftB = scene.world.clock.now.seconds
                }
            }
            XCTAssertEqual(runs, ["Depot>M", "M>B"], "block sections \(blockSections)")
            let left = try XCTUnwrap(leftB, "the run from B was sent out (block sections \(blockSections))")
            XCTAssertLessThanOrEqual(left, 691 * 60, "and left on time")
            XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
        }
    }

    /// A run from M, which the depot's lead faces, is served straight out
    /// of the depot as before.
    func testARunFromTheSideTheLeadFacesIsServedStraightOut() throws {
        var scene = try makeScene(.inDepot, runs: [Self.run(from: 1, to: 2, at: 660)])
        var runs: [String] = []
        var last: [ScheduledStop] = []
        for _ in 0..<60 {
            try scene.world.advance(ticks: 1)
            let train = try XCTUnwrap(scene.world.train(id: scene.train))
            if train.isDeadheading, train.timetable != last {
                last = train.timetable
                runs.append(train.timetable.map { scene.world.station(id: $0.station)?.name ?? "?" }.joined(separator: ">") + (train.timetable.last?.reverses == true ? "!" : ""))
            }
        }
        XCTAssertEqual(runs, ["Depot>M"])
    }

    // MARK: - Batches and saves

    /// Minute by minute and in one batch end alike, and a save made while
    /// the train is on its way to turn back loads as the same world.
    func testABatchEndsWhereMinutesDoAndASaveLoads() throws {
        let scene = try makeScene(.atB)
        var single = scene.world
        var midway: GameWorld?
        for _ in 0..<120 {
            try single.advance(ticks: 1)
            if midway == nil, let train = single.train(id: scene.train), train.isDeadheading, single.turnsBack(train), case .travellingToStop? = train.execution { midway = single }
        }
        var batched = scene.world
        try batched.advance(ticks: 120)
        XCTAssertEqual(batched, single)
        let saved = try XCTUnwrap(midway, "the train was on its way to turn back")
        let data = try JSONEncoder().encode(SavedGame(world: saved))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: data).world, saved)
        // Out of the depot too.
        let out = try makeScene(.inDepot, runs: [Self.run(from: 0, to: 2, at: 690)])
        single = out.world
        for _ in 0..<110 { try single.advance(ticks: 1) }
        batched = out.world
        try batched.advance(ticks: 110)
        XCTAssertEqual(batched, single)
    }
}
