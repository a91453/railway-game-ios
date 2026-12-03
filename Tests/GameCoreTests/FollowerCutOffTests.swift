@testable import GameCore
import XCTest

/// Decision 562: with block sections a train following others holds only
/// the track it has taken (decision 212), so another train could join its
/// route ahead of it. When that train ended its service, or turned round,
/// at a berth on the follower's route, the follower could never follow it
/// (``GameWorld/isLeading(_:onto:for:)``) and waited behind it for good:
/// the Taoyuan Airport MRT's 18 and 29 at Airport Terminal 2 (decision
/// 556), 18 turning back over the crossover 29 stood on.
///
///   n5 ──e4──╮
///   n1 ──e1── J ──e2── n3 ──e3── n4
///   (S1: F on e4, C on e1)   (LA and S2 on e2, S3 and LZ on e3)
///
/// L leaves LA for LZ at 1:00 and takes its route whole. F leaves S1's
/// side berth at 1:00 for S2 and S3, following L; C leaves S1's main berth
/// at 1:05 for S2, where its service ends, following L too. C has the
/// lower number, so it took the junction first and stood at S2 for good,
/// F behind it. Now C waits at S1 until F has gone by.
final class FollowerCutOffTests: XCTestCase {
    private static let edgeLength: Int64 = 200_000

    private func forward(_ edge: Int) -> TrackTraversal {
        TrackTraversal(edge: .edge(edge), direction: .forward)
    }

    private struct Scene {
        var world: GameWorld
        let s1: StationID
        let leader: TrainID
        let cutting: TrainID
        let follower: TrainID
        let s2: StationID
        let s3: StationID
        let la: StationID
    }

    /// With `siding`, a track e5 from n6 into n3 and a station S4 on it,
    /// where O stands off L's way.
    private func makeScene(siding: Bool = false, cuttingDue: Int64 = 1_200) throws -> Scene {
        let length = Self.edgeLength
        var world = try GameWorld(
            bounds: WorldBounds(width: 3 * length + 4_096, height: 16_384), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        let junction = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + length, y: 4_096))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + 2 * length, y: 4_096))
        let n4 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + 3 * length, y: 4_096))
        let n5 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 14_336))
        try world.buildTrackEdge(from: n1, to: junction)  // e1
        try world.buildTrackEdge(from: junction, to: n3)  // e2
        try world.buildTrackEdge(from: n3, to: n4)        // e3
        try world.buildTrackEdge(from: n5, to: junction)  // e4
        let e4 = try XCTUnwrap(world.trackEdge(.edge(4))?.length)
        let s1 = try world.buildStation(named: "S1", at: PlanPoint(x: 1_024 + length - 20_000, y: 8_192)).id
        try world.addTrackPlatform(s1, on: .edge(1), from: length - 40_000, to: length - 20_000)
        try world.addTrackPlatform(s1, on: .edge(4), from: e4 - 40_000, to: e4 - 20_000)
        let la = try world.buildStation(named: "LA", at: PlanPoint(x: 1_024 + length + 40_000, y: 2_048)).id
        try world.addTrackPlatform(la, on: .edge(2), from: 30_000, to: 50_000)
        let s2 = try world.buildStation(named: "S2", at: PlanPoint(x: 1_024 + 2 * length - 20_000, y: 2_048)).id
        try world.addTrackPlatform(s2, on: .edge(2), from: length - 40_000, to: length - 20_000)
        let s3 = try world.buildStation(named: "S3", at: PlanPoint(x: 1_024 + 2 * length + 70_000, y: 2_048)).id
        try world.addTrackPlatform(s3, on: .edge(3), from: 60_000, to: 80_000)
        let lz = try world.buildStation(named: "LZ", at: PlanPoint(x: 1_024 + 3 * length - 20_000, y: 2_048)).id
        try world.addTrackPlatform(lz, on: .edge(3), from: length - 40_000, to: length - 20_000)
        if siding {
            let n6 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + 3 * length, y: 14_336))
            try world.buildTrackEdge(from: n6, to: n3)  // e5
            let s4 = try world.buildStation(named: "S4", at: PlanPoint(x: 1_024 + 3 * length - 30_000, y: 14_336)).id
            try world.addTrackPlatform(s4, on: .edge(5), from: 20_000, to: 40_000)
        }
        world.setBlockSections(true)

        func service(_ name: String, on edge: Int, at end: Int64, _ calls: [(StationID, Int64, Int64)]) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(forward(edge), offset: end))
            try world.setTrainMovementRate(id, to: 4_096)
            try world.setTrainContinuation(id, along: [], stoppingAt: end)
            try world.setTrainTimetable(id, to: calls.map {
                ScheduledStop(station: $0.0, arrival: GameTime(seconds: $0.1), departure: GameTime(seconds: $0.2))
            })
            return id
        }
        let leader = try service("L", on: 2, at: 50_000, [(la, 0, 60), (lz, 1_800, 1_800)])
        let cutting = try service("C", on: 1, at: length - 20_000, [(s1, 0, 65), (s2, cuttingDue, cuttingDue)])
        let follower = try service("F", on: 4, at: e4 - 20_000, [(s1, 0, 60), (s2, 1_200, 1_260), (s3, 2_400, 2_400)])
        try world.setTrafficControl(true)
        for id in [leader, cutting, follower] {
            try world.startTrainService(id)
        }
        return Scene(world: world, s1: s1, leader: leader, cutting: cutting, follower: follower, s2: s2, s3: s3, la: la)
    }

    /// F calls at S2 and S3; C, held at S1 until F has gone by, then ends
    /// its service at S2. Before decision 562 C took the junction ahead of
    /// F and F stood behind it for good, never reaching S2. No two trains
    /// ever hold the same track.
    func testATrainEndingItsServiceDoesNotCutInAheadOfAFollower() throws {
        var scene = try makeScene()
        scene.world.setSpeed(.x10)
        var followerAt: [StationID] = []
        var cuttingLeft: GameTime?
        for second in 0..<3_600 {
            try scene.world.advance(ticks: 1)
            for station in scene.world.stationsStoppedAt(by: scene.follower) where station != scene.s1 && followerAt.last != station {
                followerAt.append(station)
            }
            if cuttingLeft == nil, case .travellingToStop? = scene.world.train(id: scene.cutting)?.execution {
                cuttingLeft = scene.world.clock.now
            }
            let held = [scene.leader, scene.cutting, scene.follower].map { Set(scene.world.heldResources(of: $0)) }
            XCTAssertTrue(held[0].isDisjoint(with: held[1]) && held[0].isDisjoint(with: held[2]) && held[1].isDisjoint(with: held[2]),
                          "second \(second)")
            if [scene.leader, scene.cutting, scene.follower].allSatisfy({ scene.world.train(id: $0)?.execution == nil }) { break }
        }
        XCTAssertEqual(followerAt, [scene.s2, scene.s3], "F calls at S2 and S3")
        XCTAssertNil(scene.world.train(id: scene.follower)?.execution, "F's service is done")
        XCTAssertNil(scene.world.train(id: scene.cutting)?.execution, "C's service is done")
        XCTAssertEqual(scene.world.stationsStoppedAt(by: scene.cutting), [scene.s2], "C ends at S2")
        XCTAssertGreaterThan(try XCTUnwrap(cuttingLeft).seconds, 65, "C waited for F")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// The rule itself, at 1:06: F follows L, and C, ending its service at
    /// S2 on F's route, is held by F. Going on from S2 to S3 it could be
    /// followed, and is not held. O, at S4 off n3 bound west for S2 and LA,
    /// runs along F's route the other way, and is held by F.
    func testOnlyATrainTheFollowerCouldNeverFollowIsHeld() throws {
        var scene = try makeScene(siding: true)
        let s4 = try XCTUnwrap(scene.world.stations.first { $0.name == "S4" }?.id)
        let o = try scene.world.purchaseTrain(named: "O").id
        try scene.world.setTrainCars(o, to: 2)
        try scene.world.placeTrain(o, at: .onEdge(forward(5), offset: 40_000))
        try scene.world.setTrainMovementRate(o, to: 4_096)
        try scene.world.setTrainContinuation(o, along: [], stoppingAt: 40_000)
        try scene.world.setTrainTimetable(o, to: [
            ScheduledStop(station: s4, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 3_000)),
            ScheduledStop(station: scene.s2, arrival: GameTime(seconds: 3_300), departure: GameTime(seconds: 3_360)),
            ScheduledStop(station: scene.la, arrival: GameTime(seconds: 3_600), departure: GameTime(seconds: 3_600)),
        ])
        try scene.world.startTrainService(o)
        scene.world.setSpeed(.x1)
        try scene.world.advance(ticks: 10 * 66)
        let follower = try XCTUnwrap(scene.world.train(id: scene.follower))
        XCTAssertTrue(scene.world.isFollowing(follower), "F follows L")
        let cutting = try XCTUnwrap(scene.world.train(id: scene.cutting))
        XCTAssertEqual(cutting.execution, .waitingAtStop(0, cycle: 0), "C has not left")
        var memo = GameWorld.DirectionMemo()
        let leaving = try XCTUnwrap(scene.world.departureRequest(of: cutting, memo: &memo))
        XCTAssertEqual(scene.world.followerCutOff(by: leaving, memo: &memo), scene.follower)
        guard case .held(let by) = scene.world.reserving(leaving, following: true, memo: &memo) else { return XCTFail("C is held") }
        XCTAssertEqual(by, scene.follower)

        var goingOn = leaving
        goingOn.timetable.append(ScheduledStop(station: scene.s3, arrival: GameTime(seconds: 2_000), departure: GameTime(seconds: 2_000)))
        XCTAssertNil(scene.world.followerCutOff(by: goingOn, memo: &memo), "C going on from S2")

        // O as it would set off at 50:00, at 1:06.
        var westbound = try XCTUnwrap(scene.world.train(id: o))
        XCTAssertEqual(westbound.execution, .waitingAtStop(0, cycle: 0))
        let path = try XCTUnwrap(scene.world.path(from: try XCTUnwrap(westbound.position), toStation: scene.s2))
        scene.world.follow(path, &westbound)
        westbound.execution = .travellingToStop(1, cycle: 0)
        XCTAssertEqual(scene.world.followerCutOff(by: westbound, memo: &memo), scene.follower, "O comes at F")
    }

    /// Decision 1071, continued: C as a pull-out, out of depot S1 to stand
    /// at S2 for a run of its line. F, which C would cut off there, is due
    /// at S2 at 20:00. With C due at S2 at 05:00 and the run leaving S2 at
    /// 09:00, more than ten minutes before F, C is not held: it is gone by
    /// the time F comes (the Yilan Line's run 18 out of Yilan's yard, held
    /// for the 402 due an hour after it would have left, was never sent).
    /// With the run at 15:00 it is held as before.
    func testAPullOutGoneBeforeTheFollowerComesIsNotHeld() throws {
        XCTAssertNil(try pullOutCutOff(due: 300, run: 540), "C's run leaves S2 at 09:00")
        XCTAssertEqual(try pullOutCutOff(due: 300, run: 900), .follower, "C's run leaves S2 at 15:00")
    }

    /// Decision 1071, continued: a pull-out timetabled to reach S2 only
    /// after its run's start does not leave on that run, so it is held as
    /// before: C due at S2 at 20:00, its run at 09:00.
    func testAPullOutDueAfterItsRunIsHeld() throws {
        XCTAssertEqual(try pullOutCutOff(due: 1_200, run: 540), .follower, "C is due at S2 after its run leaves")
    }

    private enum CutOff { case follower, other }

    /// The train `C`, a pull-out due at S2 at `due` for a run of its line
    /// leaving S2 at `run`, cuts off, if any.
    private func pullOutCutOff(due: Int64, run start: Int64) throws -> CutOff? {
        var scene = try makeScene(cuttingDue: due)
        scene.world.setSpeed(.x1)
        try scene.world.advance(ticks: 10 * 66)
        let follower = try XCTUnwrap(scene.world.train(id: scene.follower))
        XCTAssertEqual(follower.execution, .travellingToStop(1, cycle: 0), "F is on its way to S2")
        try scene.world.setStationDepot(scene.s1, to: true)
        let line = try scene.world.createLine(named: "Runs", stops: [scene.s2, scene.s3]).id
        try scene.world.setLineDepots(line, to: [scene.s1])
        let index = try XCTUnwrap(scene.world.lines.firstIndex { $0.id == line })
        let cutting = try XCTUnwrap(scene.world.train(id: scene.cutting))
        var memo = GameWorld.DirectionMemo()
        let leaving = try XCTUnwrap(scene.world.departureRequest(of: cutting, memo: &memo))
        // C runs its service already, so it joins the line's trains after.
        try scene.world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: start, departure: start), LineRunTime(arrival: start + 600, departure: start + 600),
        ])])
        scene.world.lines[index].trains = [scene.cutting]
        guard let cut = scene.world.followerCutOff(by: leaving, memo: &memo) else { return nil }
        return cut == scene.follower ? .follower : .other
    }

    /// Decision 1112: a follower that stands behind a train waiting for
    /// the candidate's own track is not waited for.
    ///
    ///                          ╭─e2─ m ─e3─╮
    ///   n1 ─────────e1──────── J ────e4──── K ────e5──── n4
    ///   (S0: F, SA: T, SB: C)   (X on e2)     (Y, Z on e5)
    ///
    /// C leaves SB for X, on the loop, and then Y, where its service ends.
    /// T leaves SA for X behind it and comes to a stand on the main track
    /// short of C. F leaves S0 for Z by the main track e4, past Y, behind
    /// T. Leaving X, C would cut F off at Y, so it waited for F; F waited
    /// for T, and T for C's platform: a ring no deadlock was found in (the
    /// Yilan Line's 14 at Luodong, held for the empty 8, which stood
    /// behind 4, 6 and 12, 12 bound for 14's platform).
    private func ringScene() throws -> (world: GameWorld, cutting: TrainID, between: TrainID, follower: TrainID, x: StationID, y: StationID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 600_000, height: 16_384), economy: fixtureEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 385_024, y: 4_096))
        let m1 = try world.buildTrackNode(at: WorldCoordinate(x: 393_024, y: 4_496))
        let m2 = try world.buildTrackNode(at: WorldCoordinate(x: 433_024, y: 4_496))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 441_024, y: 4_096))
        let n4 = try world.buildTrackNode(at: WorldCoordinate(x: 585_024, y: 4_096))
        try world.buildTrackEdge(from: n1, to: j)   // e1
        try world.buildTrackEdge(from: j, to: m1)   // e2
        try world.buildTrackEdge(from: m1, to: m2)  // e3
        try world.buildTrackEdge(from: m2, to: k)   // e4
        try world.buildTrackEdge(from: j, to: k)    // e5
        try world.buildTrackEdge(from: k, to: n4)   // e6
        func station(_ name: String, on edge: Int, from: Int64, at x: Int64) throws -> StationID {
            let id = try world.buildStation(named: name, at: PlanPoint(x: x, y: edge == 3 ? 8_192 : 2_048)).id
            try world.addTrackPlatform(id, on: .edge(edge), from: from, to: from + 20_000)
            return id
        }
        let s0 = try station("S0", on: 1, from: 40_000, at: 51_024)
        let sa = try station("SA", on: 1, from: 230_000, at: 241_024)
        let sb = try station("SB", on: 1, from: 340_000, at: 351_024)
        let x = try station("X", on: 3, from: 0, at: 403_024)
        let y = try station("Y", on: 6, from: 20_000, at: 471_024)
        let z = try station("Z", on: 6, from: 80_000, at: 531_024)
        world.setBlockSections(true)

        func service(_ name: String, at end: Int64, _ calls: [(StationID, Int64, Int64)]) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(forward(1), offset: end))
            try world.setTrainMovementRate(id, to: 4_096)
            try world.setTrainContinuation(id, along: [], stoppingAt: end)
            try world.setTrainTimetable(id, to: calls.map {
                ScheduledStop(station: $0.0, arrival: GameTime(seconds: $0.1), departure: GameTime(seconds: $0.2))
            })
            return id
        }
        let cutting = try service("C", at: 360_000, [(sb, 0, 10), (x, 300, 1_500), (y, 1_800, 1_800)])
        let between = try service("T", at: 250_000, [(sa, 0, 20), (x, 1_600, 1_600)])
        let follower = try service("F", at: 60_000, [(s0, 0, 30), (z, 2_400, 2_400)])
        try world.setTrafficControl(true)
        for id in [cutting, between, follower] {
            try world.startTrainService(id)
        }
        return (world, cutting, between, follower, x, y)
    }

    /// At 24:50 T stands on the main track between its calls, F behind it,
    /// and C, as it would leave X at 25:00, is held by neither. Before
    /// decision 1112 it was held by F, and none of the three moved again;
    /// now C goes to Y and T takes its place at X.
    func testAFollowerBehindATrainWaitingForTheCandidateIsNotWaitedFor() throws {
        var scene = try ringScene()
        scene.world.setSpeed(.x1)
        try scene.world.advance(ticks: 10 * 1_490)
        let between = try XCTUnwrap(scene.world.train(id: scene.between))
        XCTAssertEqual(between.execution, .travellingToStop(1, cycle: 0), "T is on its way to X")
        guard case .onEdge(forward(1), _)? = between.position else { return XCTFail("T stands on the main track") }
        XCTAssertEqual(scene.world.trainHoldingRoute(of: scene.between), scene.cutting, "T waits for C's platform")
        let follower = try XCTUnwrap(scene.world.train(id: scene.follower))
        XCTAssertTrue(scene.world.isFollowing(follower), "F follows T")
        XCTAssertEqual(scene.world.trainHoldingRoute(of: scene.follower), scene.between, "F waits for T")

        var leaving = try XCTUnwrap(scene.world.train(id: scene.cutting))
        XCTAssertEqual(leaving.execution, .waitingAtStop(1, cycle: 0), "C stands at X")
        let path = try XCTUnwrap(scene.world.path(from: try XCTUnwrap(leaving.position), toStation: scene.y))
        scene.world.follow(path, &leaving)
        leaving.execution = .travellingToStop(2, cycle: 0)
        var memo = GameWorld.DirectionMemo()
        XCTAssertEqual(scene.world.keptStanding(by: leaving, scene.world.occupied(leaving), memo: &memo),
                       [scene.world.occupied(between), scene.world.occupied(follower)], "T waits for C, and F for T")
        XCTAssertNil(scene.world.followerCutOff(by: leaving, memo: &memo), "F stands behind T, which waits for C")

        try scene.world.advance(ticks: 10 * 600)
        XCTAssertEqual(scene.world.stationsStoppedAt(by: scene.cutting), [scene.y], "C ends at Y")
        XCTAssertNil(scene.world.train(id: scene.cutting)?.execution, "C's service is done")
        XCTAssertEqual(scene.world.stationsStoppedAt(by: scene.between), [scene.x], "T reaches X")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }
}
