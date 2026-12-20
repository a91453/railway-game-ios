import Foundation
@testable import GameCore
import XCTest

/// Decision 1286 (CORE-EMPTY-RUN-OWN-PLATFORMS): an empty run to a stop of
/// its line keeps to the line's own platforms there, where the line
/// names lists of platforms (decision 740).
///
/// Two lines share stations M and A, each with its own platforms, and
/// their tracks meet at J, as Hong Kong's Tung Chung Line and Airport
/// Express do once the Airport Express runs on the Tung Chung Line's
/// track (decision 1281). The Express's platforms are the nearer ones
/// from the Local's depot.
///
///                              ┌──e3── XM (M) ──e4── XA (A)
///   W ──e1── N ──e2──────── J ┤             ┌──e8── LM2 (M, a bay)
///   Depot ──e9──┘              └──e5──── S ┤
///                                           └──e6── LM1 (M) ──e7──── LA (A)
///
/// Edge `en` is `.edge(n)`. The Local names LM1 and then LM2 for its legs
/// into M, and LA, one platform, at A, its end.
final class EmptyRunOwnPlatformsTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let a: StationID
        let m: StationID
        let w: StationID
        let depot: StationID
        let local: LineID
        let express: LineID
        var trains: [String: TrainID]
    }

    /// A run of a line calling at A, M and W, from stop `from` to W, its
    /// first departure at `minute`.
    private func run(from: Int, at minute: Int64) -> LineRun {
        LineRun(from: from, to: 2, times: (0...(2 - from)).map { call in
            let at = (minute + Int64(call) * 10) * 60
            return LineRunTime(arrival: at, departure: at)
        })
    }

    /// The layout at 09:50, the Local with `runs` and, with `lists`, its
    /// lists of platforms; a train of the Local in the depot, and trains
    /// of no line standing at the ends of `standing`'s edges.
    private func makeScene(runs: [LineRun], lists: Bool = true, standing: [Int] = []) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 106_496, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 590), speed: .normal)
        )
        func node(_ x: Int64, _ y: Int64) throws -> TrackNodeID {
            try world.buildTrackNode(at: WorldCoordinate(x: x * 1_024, y: y * 512))
        }
        // Every turnout within 1 in 16 of straight on (see `TrackNodeEnd`).
        let start = try node(1, 16), n = try node(20, 16), j = try node(30, 16)
        let xm = try node(50, 18), xa = try node(70, 20)
        let s = try node(50, 14), lm1 = try node(70, 12), la = try node(102, 8), lm2 = try node(76, 14)
        let d = try node(1, 14)
        try world.buildTrackEdge(from: start, to: n) // e1
        try world.buildTrackEdge(from: n, to: j)     // e2
        try world.buildTrackEdge(from: j, to: xm)    // e3
        try world.buildTrackEdge(from: xm, to: xa)   // e4
        try world.buildTrackEdge(from: j, to: s)     // e5
        try world.buildTrackEdge(from: s, to: lm1)   // e6
        try world.buildTrackEdge(from: lm1, to: la)  // e7
        try world.buildTrackEdge(from: s, to: lm2)   // e8
        try world.buildTrackEdge(from: d, to: n)     // e9
        let w = try world.buildStation(named: "W", at: PlanPoint(x: 4_096, y: 10_240)).id
        let m = try world.buildStation(named: "M", at: PlanPoint(x: 56_320, y: 8_192)).id
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 80_000, y: 8_192)).id
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 4_096, y: 4_096)).id
        var platforms: [Int: TrackPlatform] = [:]
        for (station, edges) in [(w, [1]), (m, [3, 6, 8]), (a, [4, 7]), (depot, [9])] {
            for edge in edges {
                let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
                // The depot's siding at its far end from the line.
                let (from, to) = edge == 9 ? (Int64(1_024), Int64(9_216)) : (length - 10_240, length - 2_048)
                try world.addTrackPlatform(station, on: .edge(edge), from: from, to: to)
                platforms[edge] = try XCTUnwrap(world.network.platforms(of: station).first { $0.edge == .edge(edge) })
            }
        }
        try world.setStationDepot(depot, to: true)
        let local = try world.createLine(named: "Local", stops: [a, m, w]).id
        try world.setLineRuns(local, to: runs)
        try world.setLineDepots(local, to: [depot])
        if lists {
            try world.setLineRoutePreferences(local, to: [
                LineRoutePreference(from: 0, to: 1, platform: platforms[6]!, alternates: [platforms[8]!]),
                LineRoutePreference(from: 2, to: 1, platform: platforms[6]!, alternates: [platforms[8]!]),
                LineRoutePreference(from: 1, to: 0, platform: platforms[7]!),
            ])
        }
        // The Express, with a run late at night: a line with runs calls
        // at M and A too.
        let express = try world.createLine(named: "Express", stops: [a, m, w]).id
        try world.setLineRuns(express, to: [run(from: 0, at: 23 * 60)])
        var placed: [String: TrainID] = [:]
        func place(_ name: String, onEdge edge: Int, line: LineID?) throws {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            let platform = try XCTUnwrap(platforms[edge])
            let offset = platform.end
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            if let line { try world.assignTrain(id, to: line) }
            placed[name] = id
        }
        try place("T1", onEdge: 9, line: local)
        for edge in standing { try place("S\(edge)", onEdge: edge, line: nil) }
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        return Scene(world: world, a: a, m: m, w: w, depot: depot, local: local, express: express, trains: placed)
    }

    /// Plays `scene` until T1 is on its way out of the depot, at most
    /// `minutes`: the edge its way ends on, or `nil` when it stays in.
    private func boundFor(_ scene: inout Scene, within minutes: Int = 30) throws -> TrackEdgeID? {
        let t1 = try XCTUnwrap(scene.trains["T1"])
        for _ in 0..<minutes {
            try scene.world.advance(ticks: 1)
            if let train = scene.world.train(id: t1), case .travellingToStop? = train.execution, train.isDeadheading {
                return train.movement.edges.last
            }
        }
        return nil
    }

    // MARK: - The berths

    func testTheBerthsAnEmptyRunKeepsTo() throws {
        let scene = try makeScene(runs: [run(from: 0, at: 610)])
        let world = scene.world
        var memo = GameWorld.PathMemo()
        let local = try XCTUnwrap(world.line(id: scene.local)), express = try XCTUnwrap(world.line(id: scene.express))
        // Rule 1: at M, the platforms its legs into M name.
        XCTAssertEqual(world.ownBerths(of: local, at: scene.m, length: 0, memo: &memo).map { Set($0.map(\.traversal.edge)) }, [.edge(6), .edge(8)])
        // Rule 2: at A, its end, the berths with a way on to them.
        XCTAssertEqual(world.ownBerths(of: local, at: scene.a, length: 0, memo: &memo).map { Set($0.map(\.traversal.edge)) }, [.edge(7)])
        // At W every platform is its own; a depot is none of its stops.
        XCTAssertNil(world.ownBerths(of: local, at: scene.w, length: 0, memo: &memo))
        XCTAssertNil(world.ownBerths(of: local, at: scene.depot, length: 0, memo: &memo))
        // A line without lists stops anywhere, as before.
        for station in [scene.a, scene.m, scene.w] {
            XCTAssertNil(world.ownBerths(of: express, at: station, length: 0, memo: &memo))
        }
        let plain = try makeScene(runs: [run(from: 0, at: 610)], lists: false)
        let unlisted = try XCTUnwrap(plain.world.line(id: plain.local))
        var other = GameWorld.PathMemo()
        XCTAssertNil(plain.world.ownBerths(of: unlisted, at: plain.a, length: 0, memo: &other))
    }

    // MARK: - Out of the depot to the line's end

    /// A run from A: the train out of the depot runs to LA, the Local's
    /// platform there, past the nearer XA.
    func testOutOfTheDepotToItsOwnPlatformAtTheEnd() throws {
        var scene = try makeScene(runs: [run(from: 0, at: 610)])
        XCTAssertEqual(try boundFor(&scene), .edge(7), "to LA")
        let t1 = try XCTUnwrap(scene.trains["T1"])
        // It took the run from A, calling at one of its own platforms at M.
        // (Decision 1701: at W, behind the depot's points, it then turns
        // back for the depot, so its last timetable is no longer the run's.)
        var tookTheRun = false
        for _ in 0..<40 {
            try scene.world.advance(ticks: 1)
            let train = try XCTUnwrap(scene.world.train(id: t1))
            if !train.isDeadheading, train.execution != nil, train.timetable.first?.station == scene.a { tookTheRun = true }
        }
        XCTAssertTrue(tookTheRun, "it took the Local's run from A")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Without lists, as before the decision: to the nearest platform of
    /// A, the Express's.
    func testWithoutListsToTheNearestPlatformAsBefore() throws {
        var scene = try makeScene(runs: [run(from: 0, at: 610)], lists: false)
        XCTAssertEqual(try boundFor(&scene), .edge(4), "to XA")
    }

    /// LA taken: the train stays in the depot, though XA is free.
    func testItStaysInTheDepotWhileItsOwnPlatformIsTaken() throws {
        var scene = try makeScene(runs: [run(from: 0, at: 610)], standing: [7])
        XCTAssertNil(try boundFor(&scene), "it stays in the depot")
        var plain = try makeScene(runs: [run(from: 0, at: 610)], lists: false, standing: [7])
        XCTAssertEqual(try boundFor(&plain), .edge(4), "without lists, to XA as before")
    }

    // MARK: - Out of the depot to a stop between

    /// A run from M: to LM1, the first platform of the Local's list
    /// there, past the nearer XM.
    func testOutOfTheDepotToAPlatformOfItsList() throws {
        var scene = try makeScene(runs: [run(from: 1, at: 610)])
        XCTAssertEqual(try boundFor(&scene), .edge(6), "to LM1")
        var plain = try makeScene(runs: [run(from: 1, at: 610)], lists: false)
        XCTAssertEqual(try boundFor(&plain), .edge(3), "without lists, to XM as before")
    }

    /// LM1 taken: to LM2, the list's next.
    func testToTheNextPlatformOfItsListWhenTheFirstIsTaken() throws {
        var scene = try makeScene(runs: [run(from: 1, at: 610)], standing: [6])
        XCTAssertEqual(try boundFor(&scene), .edge(8), "to LM2")
    }

    /// Both taken: it stays in the depot, though XM is free.
    func testItStaysInTheDepotWhileItsListIsTaken() throws {
        var scene = try makeScene(runs: [run(from: 1, at: 610)], standing: [6, 8])
        XCTAssertNil(try boundFor(&scene), "it stays in the depot")
    }

    // MARK: - On its way

    /// An empty run kept from its platform by a train that took it after
    /// it was sent out waits for one of its own; the ways the dispatcher
    /// tries for it are to its own platforms only.
    func testTheWaysTriedForAnEmptyRunAreToItsOwnPlatforms() throws {
        var scene = try makeScene(runs: [run(from: 1, at: 610)])
        _ = try boundFor(&scene)
        let t1 = try XCTUnwrap(scene.trains["T1"])
        let train = try XCTUnwrap(scene.world.train(id: t1))
        var memo = GameWorld.PathMemo()
        let tried = try XCTUnwrap(scene.world.listedDepartures(of: train, memo: &memo))
        XCTAssertEqual(tried.map { $0.movement.edges.last }, [.edge(6), .edge(8)], "LM1, where it is bound, then LM2; never XM")
    }
}
