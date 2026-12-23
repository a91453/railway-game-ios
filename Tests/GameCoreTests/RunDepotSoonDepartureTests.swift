@testable import GameCore
import XCTest

/// Decision 1880: without block sections, a train standing in the way of a
/// waiting service is not sent into a far depot (decision 297) when its own
/// next run leaves well before it could be in, no other train is there for
/// that run and the run's way out is free: it waits for its run and clears
/// the track by leaving on it (``GameWorld/leavesBeforeIn(_:of:at:way:on:memo:)``).
///
///   B ── X ──e0── J ──e1── A ── K ──e2── C
///                               └──e3── D (Depot, far)
///
/// A's one platform is on `e1`, B's and X's on `e0`; edge `en` is `.edge(n + 1)`.
final class RunDepotSoonDepartureTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let a: StationID
        let depot: StationID
        let trains: [TrainID]
    }

    private func forward(_ edge: Int) -> TrackTraversal {
        TrackTraversal(edge: .edge(edge + 1), direction: .forward)
    }

    /// At 10:00, under traffic control without block sections, a line with
    /// runs from B to A at 10:01, from B to C at 10:05 leaving X at 10:12,
    /// and from A to C at the minute `next`; T1 and T2 at B, T1 ahead. With
    /// `another`, T1 stands at A from the start (the 10:01 run left out),
    /// T3 behind it;
    /// with `blocked`, a train of no line stands at C's one platform.
    private func makeScene(next: Int64 = 618, another: Bool = false, blocked: Bool = false) throws -> Scene {
        let depotAt: Int64 = 1_450_000
        let depotY = 8_192 + (depotAt - 313_344) / 46
        var world = try GameWorld(
            bounds: WorldBounds(width: depotAt + 2_048, height: depotY + 7_168), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
        )
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 288_768, y: 8_192))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 313_344, y: 8_192))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 337_920, y: 8_192))
        // Within 1 in 16 of straight on from `e1`.
        let d = try world.buildTrackNode(at: WorldCoordinate(x: depotAt, y: depotY))
        try world.buildTrackEdge(from: start, to: j) // e0
        try world.buildTrackEdge(from: j, to: k)     // e1
        try world.buildTrackEdge(from: k, to: end)   // e2
        try world.buildTrackEdge(from: k, to: d)     // e3
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 10_240)).id
        try world.addTrackPlatform(b, on: .edge(1), from: 1_024, to: 11_264)
        let x = try world.buildStation(named: "X", at: PlanPoint(x: 104_448, y: 10_240)).id
        try world.addTrackPlatform(x, on: .edge(1), from: 100_000, to: 108_192)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 301_056, y: 10_240)).id
        let c = try world.buildStation(named: "C", at: PlanPoint(x: 333_824, y: 10_240)).id
        let depot = try world.buildStation(named: "D", at: PlanPoint(x: depotAt - 6_144, y: depotY + 3_072)).id
        for (station, edge) in [(a, 1), (c, 2), (depot, 3)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge + 1))?.length)
            try world.addTrackPlatform(station, on: .edge(edge + 1), from: length - 10_240, to: length - 2_048)
        }
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "Main", stops: [b, x, a, c]).id
        func time(_ arrival: Int64, _ departure: Int64) -> LineRunTime { LineRunTime(arrival: arrival * 60, departure: departure * 60) }
        try world.setLineRuns(line, to: (another ? [] : [
            LineRun(from: 0, to: 2, times: [time(601, 601), time(603, 604), time(610, 610)]),
        ]) + [
            LineRun(from: 0, to: 3, times: [time(605, 605), time(607, 612), time(618, 619), time(625, 625)]),
            LineRun(from: 2, to: 3, times: [time(next, next), time(next + 10, next + 10)]),
        ])
        try world.setLineDepots(line, to: [depot])
        var trains: [TrainID] = []
        let atA = try XCTUnwrap(world.trackEdge(.edge(2))?.length) - 2_048
        let places: [(String, Int, Int64)] = another
            ? [("T1", 1, atA), ("T2", 0, 10_240), ("T3", 1, atA - 3_072)]
            : [("T1", 0, 10_240), ("T2", 0, 7_168)]
        for (name, edge, offset) in places {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(forward(edge), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            trains.append(id)
        }
        if blocked {
            let id = try world.purchaseTrain(named: "Parked").id
            let offset = try XCTUnwrap(world.trackEdge(.edge(3))?.length) - 2_048
            try world.placeTrain(id, at: .onEdge(forward(2), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
        }
        try world.setTrafficControl(true)
        return Scene(world: world, a: a, depot: depot, trains: trains)
    }

    /// Whether T1 sets off for the depot by its 10:18 run.
    private func goesIn(_ scene: inout Scene) throws -> Bool {
        for _ in 0..<18 {
            try scene.world.advance(ticks: 1)
            if scene.world.train(id: scene.trains[0])?.timetable.last?.station == scene.depot { return true }
        }
        return false
    }

    /// T1 stands at A for the 10:18 run as T2, due out of X at 10:12, waits
    /// for its track: T1 stays, leaves on time, and T2 runs on behind it.
    func testATrainWhoseRunLeavesWellBeforeItCouldBeInStaysForIt() throws {
        var scene = try makeScene()
        for _ in 0..<12 { try scene.world.advance(ticks: 1) }
        var memo = GameWorld.DispatchMemo()
        XCTAssertEqual(scene.world.stationsStoppedAt(by: scene.trains[0]), [scene.a])
        XCTAssertTrue(scene.world.trainsInTheWay(memo: &memo.directions).contains(scene.trains[0]), "T1 is in T2's way")
        XCTAssertEqual(scene.world.runDepotEntryCandidates(of: scene.world.lines[0], memo: &memo), [])
        var left: GameTime?
        for _ in 0..<30 {
            try scene.world.advance(ticks: 1)
            XCTAssertFalse(scene.world.stationsStoppedAt(by: scene.trains[0]).contains(scene.depot), "T1 stays out of the depot")
            if left == nil, scene.world.lines[0].runDays[2] != nil { left = scene.world.clock.now }
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(left, "the 10:18 run left").minute, 619)
        XCTAssertEqual(scene.world.lines[0].runDays, [0, 0, 0], "every run left")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Its next run an hour off, T1 goes in as before.
    func testATrainWhoseRunIsFarOffGoesIn() throws {
        var scene = try makeScene(next: 690)
        XCTAssertTrue(try goesIn(&scene))
    }

    /// With T3 at A too, there for the 10:18 run, T1 goes in.
    func testATrainWhoseRunAnotherTrainCanTakeGoesIn() throws {
        var scene = try makeScene(another: true)
        XCTAssertTrue(try goesIn(&scene))
    }

    /// With C's platform taken, T1 could not leave on its run: waiting for
    /// it would clear nothing, and T1 goes in.
    func testATrainThatCouldNotLeaveOnItsRunGoesIn() throws {
        var scene = try makeScene(blocked: true)
        XCTAssertTrue(try goesIn(&scene))
    }

    func testABatchEndsWhereMinutesDo() throws {
        for scene in [try makeScene(), try makeScene(another: true), try makeScene(blocked: true)] {
            var single = scene.world
            for _ in 0..<45 { try single.advance(ticks: 1) }
            var batched = scene.world
            try batched.advance(ticks: 45)
            XCTAssertEqual(batched, single)
        }
    }
}
