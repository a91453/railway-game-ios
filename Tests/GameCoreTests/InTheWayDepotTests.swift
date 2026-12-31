@testable import GameCore
import XCTest

/// Decision 297: under traffic control a train of a line with runs,
/// standing without a service in the way of a service waiting for its
/// route, goes into its line's depot while no run from where it stands is
/// due, however soon its next run there is.
///
/// The high-speed demo built flat, with traffic control and block
/// sections: THSR 11 ended its run at Taichung at 08:45 on the inner of
/// its two southbound loops and stood there, its next run within the two
/// hours a waiting train looks ahead (decision 221). Every set calling
/// southbound queued for the other loop; at 10:00 eight of them were
/// deadlocked, THSR 1 at their head bound for THSR 11's loop, and THSR 11
/// could not leave north past them. The depot was a few kilometres south.
///
///   B ── X ──e0 (4.5 km)── J ──e1── PA ── K ──e2── C
///                               └──e3── D (Depot)
///
/// A's one platform is on `e1`, B's and X's on `e0`; edge `en` is `.edge(n + 1)`.
final class InTheWayDepotTests: XCTestCase {
    private func forward(_ edge: Int) -> TrackTraversal {
        TrackTraversal(edge: .edge(edge + 1), direction: .forward)
    }

    private struct Scene {
        var world: GameWorld
        let depot: StationID
        let c: StationID
        let t1: TrainID
        let t3: TrainID
    }

    /// At 10:00, the line Main calling at B, X, A and C, with a run from B
    /// to A at 10:01, one from B to C at 10:05 leaving X at 10:12, one
    /// from A to C at 11:30 and the depot D; T1 and T3, Main's, at B, T1
    /// ahead.
    /// Under traffic control, with block sections. With `next`, the run
    /// from A to C leaves at that minute instead, the depot is `depotAt`
    /// along, and the 10:05 run leaves X at `xLeaves`.
    private func makeScene(next: Int64 = 690, depotAt: Int64 = 360_448, xLeaves: Int64 = 612) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: depotAt + 2_048, height: 8_192 + (depotAt - 313_344) / 46 + 7_168), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
        )
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 288_768, y: 8_192))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 313_344, y: 8_192))
        let c = try world.buildTrackNode(at: WorldCoordinate(x: 337_920, y: 8_192))
        // Within 1 in 16 of straight on from `e1`.
        let d = try world.buildTrackNode(at: WorldCoordinate(x: depotAt, y: 8_192 + (depotAt - 313_344) / 46))
        try world.buildTrackEdge(from: start, to: j) // e0
        try world.buildTrackEdge(from: j, to: k)     // e1
        try world.buildTrackEdge(from: k, to: c)     // e2
        try world.buildTrackEdge(from: k, to: d)     // e3
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 10_240)).id
        try world.addTrackPlatform(b, on: .edge(1), from: 1_024, to: 9_216)
        let x = try world.buildStation(named: "X", at: PlanPoint(x: 104_448, y: 10_240)).id
        try world.addTrackPlatform(x, on: .edge(1), from: 100_000, to: 108_192)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 301_056, y: 10_240)).id
        let cStation = try world.buildStation(named: "C", at: PlanPoint(x: 333_824, y: 10_240)).id
        let depot = try world.buildStation(named: "D", at: PlanPoint(x: depotAt - 6_144, y: 8_192 + (depotAt - 313_344) / 46 + 3_072)).id
        for (station, edge) in [(a, 1), (cStation, 2), (depot, 3)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge + 1))?.length)
            // The depot's siding holds one of these trains (decision 1725: one
            // long enough for two would have room behind the first).
            try world.addTrackPlatform(station, on: .edge(edge + 1), from: length - (station == depot ? 4_096 : 10_240), to: length - 2_048)
        }
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "Main", stops: [b, x, a, cStation]).id
        try world.setLineRuns(line, to: [
            LineRun(from: 0, to: 2, times: [
                LineRunTime(arrival: 601 * 60, departure: 601 * 60), LineRunTime(arrival: 603 * 60, departure: 604 * 60),
                LineRunTime(arrival: 610 * 60, departure: 610 * 60),
            ]),
            LineRun(from: 0, to: 3, times: [
                LineRunTime(arrival: 605 * 60, departure: 605 * 60), LineRunTime(arrival: 607 * 60, departure: xLeaves * 60),
                LineRunTime(arrival: (xLeaves + 6) * 60, departure: (xLeaves + 7) * 60), LineRunTime(arrival: (xLeaves + 13) * 60, departure: (xLeaves + 13) * 60),
            ]),
            LineRun(from: 2, to: 3, times: [
                LineRunTime(arrival: next * 60, departure: next * 60), LineRunTime(arrival: (next + 10) * 60, departure: (next + 10) * 60),
            ]),
        ])
        try world.setLineDepots(line, to: [depot])
        var trains: [TrainID] = []
        // T1 at the head of B's platform, T3 behind it.
        for (name, offset) in [("T1", Int64(9_216)), ("T3", Int64(6_144))] {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(forward(0), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            trains.append(id)
        }
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        return Scene(world: world, depot: depot, c: cStation, t1: trains[0], t3: trains[1])
    }

    /// T1 runs the 10:01 run and stands at A without a service, its next
    /// run there at 11:30, within the two hours; T3, on the 10:05 run,
    /// cannot leave X for A past it: T1 goes into the depot, and T3 runs
    /// on to C.
    func testATrainInTheWayOfAWaitingServiceGoesIntoTheDepot() throws {
        var scene = try makeScene()
        for _ in 0..<40 { try scene.world.advance(ticks: 1) }
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t1).contains(scene.depot), "T1 went into the depot")
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t3).contains(scene.c), "T3 ran the 10:05 run to C")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 2194: while T1, its run ended, stands at A with T3 stopped
    /// short of it, and its line sends it into the depot at the
    /// dispatcher's next look, the two are no deadlock: T1 leaves, and T3
    /// runs on, with nothing to resolve.
    func testATrainAboutToGoIntoTheDepotIsNoDeadlock() throws {
        var scene = try makeScene(xLeaves: 607)
        var waited = 0
        for _ in 0..<40 {
            try scene.world.advance(ticks: 1)
            let world = scene.world
            XCTAssertEqual(world.deadlockedTrains(), [], "at \(world.clock.now)")
            guard let t1 = world.train(id: scene.t1), world.isSpare(t1), world.trainHoldingRoute(of: scene.t3) == scene.t1 else { continue }
            waited += 1
            var next = world
            try next.advance(ticks: 1)
            XCTAssertEqual(next.train(id: scene.t1)?.timetable.last?.station, scene.depot, "T1 is off to the depot a minute later")
        }
        XCTAssertGreaterThan(waited, 0, "T3 waited for T1, without a service, to leave")
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t1).contains(scene.depot), "T1 went into the depot")
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t3).contains(scene.c), "T3 ran the 10:05 run to C")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 2205: nor while the way into the depot is held by a train
    /// on the move, which will leave: M has just run through K towards C.
    /// One standing for good in that way, waiting for T1's track itself,
    /// would still make it a deadlock.
    func testATrainWaitingForAMovingOneToGoIntoTheDepotIsNoDeadlock() throws {
        var scene = try makeScene(xLeaves: 607)
        var asked = false
        for _ in 0..<40 where !asked {
            try scene.world.advance(ticks: 1)
            guard let t1 = scene.world.train(id: scene.t1), scene.world.isSpare(t1), scene.world.trainHoldingRoute(of: scene.t3) == scene.t1 else { continue }
            asked = true
            var world = scene.world
            let m = try world.purchaseTrain(named: "M").id
            try world.setTrainCars(m, to: 2)
            try world.placeTrain(m, at: .onEdge(forward(2), offset: 3_072))
            try world.setTrainContinuation(m, along: [], stoppingAt: 20_480)
            try world.setTrainMovementRate(m, to: 64)
            var memo = GameWorld.DispatchMemo()
            let index = try XCTUnwrap(world.trains.firstIndex { $0.id == scene.t1 })
            let leaving = try XCTUnwrap(world.runDepotEntry(of: world.lines[0], index: index, memo: &memo)?.leaving)
            guard case .held(let by) = world.reservingDeparture(leaving, memo: &memo.directions) else { return XCTFail("M is in T1's way") }
            XCTAssertEqual(by, m)
            XCTAssertEqual(world.trainHoldingRoute(of: scene.t3), scene.t1)
            XCTAssertEqual(world.deadlockedTrains(), [])
        }
        XCTAssertTrue(asked, "T3 waited for T1, without a service, to leave")
    }

    /// Decision 1125: with the depot farther off and its next run from A
    /// at 10:26, sooner than T1 could be into the depot and out again
    /// (``GameWorld/leavesBeforeBack(_:of:on:)``), and T3 not due out of
    /// X until 10:28, after it, T1 stays at A, in T3's way, and leaves on
    /// that run on time. (Sent in, it was not back for the run.)
    func testATrainWhoseRunLeavesBeforeItCouldBeBackStays() throws {
        var scene = try makeScene(next: 626, depotAt: 880_640, xLeaves: 628)
        for _ in 0..<12 { try scene.world.advance(ticks: 1) }
        let t1 = try XCTUnwrap(scene.world.train(id: scene.t1))
        XCTAssertNil(t1.execution, "T1 stands at A without a service")
        var memo = GameWorld.DirectionMemo()
        XCTAssertTrue(scene.world.leavesBeforeBack(t1, of: scene.world.lines[0], on: 626 * 60), "T1 could not be back by 10:26")
        XCTAssertFalse(scene.world.leavesBeforeBack(t1, of: scene.world.lines[0], on: 690 * 60), "T1 could be back by 11:30")
        XCTAssertFalse(scene.world.trackWanted(of: t1, before: 626 * 60, memo: &memo), "no train is due onto T1's track before 10:26")
        var left: GameTime?
        for _ in 0..<28 {
            try scene.world.advance(ticks: 1)
            if left == nil, scene.world.lines[0].runDays[2] != nil { left = scene.world.clock.now }
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(left, "the 10:26 run left").minute, 627)
        XCTAssertEqual(scene.world.lines[0].runDays.filter { $0 != nil }.count, 3, "every run left")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 1125: but with T3 due out of X at 10:12, before T1's run
    /// (``GameWorld/trackWanted(of:before:memo:)``), T1 goes into the
    /// depot as before, far as it is.
    func testATrainStandingWhereOneIsDueBeforeItsRunStillGoesIn() throws {
        var scene = try makeScene(next: 626, depotAt: 880_640)
        var wentIn = false
        for _ in 0..<40 {
            try scene.world.advance(ticks: 1)
            if scene.world.stationsStoppedAt(by: scene.t1).contains(scene.depot) { wentIn = true }
        }
        XCTAssertTrue(wentIn, "T1 went into the depot")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 1911: a train on its way wants the track of one standing
    /// there only when it is due before that one's run leaves, as late as it
    /// runs.
    func testATrainDueAfterTheRunLeavesDoesNotWantItsTrack() throws {
        var scene = try makeScene()
        for _ in 0..<5 { try scene.world.advance(ticks: 1) }
        // T1 is on its way from X to A, due at 10:10; T3 stands in for one
        // waiting at A for its run.
        let place = try XCTUnwrap(scene.world.trains.firstIndex { $0.id == scene.t1 })
        guard case .travellingToStop(2, _)? = scene.world.trains[place].execution else { return XCTFail("T1 is on its way to A") }
        var standing = try XCTUnwrap(scene.world.train(id: scene.t3))
        standing.position = .onEdge(forward(1), offset: 20_000)
        var memo = GameWorld.DirectionMemo()
        XCTAssertFalse(scene.world.trackWanted(of: standing, before: 610 * 60, memo: &memo))
        XCTAssertTrue(scene.world.trackWanted(of: standing, before: 610 * 60 + 1, memo: &memo))
    }

    /// The trains move at whole minutes, so a batch ends where minute by
    /// minute does.
    func testABatchEndsWhereMinutesDo() throws {
        let scene = try makeScene()
        var single = scene.world
        for _ in 0..<40 { try single.advance(ticks: 1) }
        var batched = scene.world
        try batched.advance(ticks: 40)
        XCTAssertEqual(batched, single)
    }
}



