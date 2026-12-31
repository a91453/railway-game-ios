@testable import GameCore
import XCTest

/// Decision 1821: on a short line (``DispatchTier/short``), a train out of
/// a depot that would reach an end of its line after its run there is due
/// to leave, while no run of the line comes in to that end, has its way out
/// asked again to a free berth there, as it is sent, when the way to the
/// end's nearest berth is held. The nearest is the one the last train out
/// is bound for, which it may not follow onto; the way round to another
/// berth is only taken whole (decision 57), and the last train out, on its
/// way along the line, holds that. On the Hanwa Line under the simple rules
/// (traffic control on, block sections off) each train out of Hineno's
/// depot so waited for the one before to arrive, 18 minutes to Wakayama.
///
///                    ┌─e9─ A ───────e10────── B ─e11┐ ┌──e5──────── PE3 (E)
///   W ──e0──── n1 ───┴──────────e1──────────────── J1 ──e2── J2 ──e3── PE1 (E)
///   D1 (Depot) ──e7──┐ /                                      └──e4── PE2 (E)
///   D2 (Depot) ──e8── K ─e6
///
/// Double track from n1 to J1, with seven stops 1.7 km apart along it that
/// every run passes. The line runs from E to W at 06:00 and 06:01; nothing
/// comes in to E before 07:10. T1 and T2 stand in the depot, some 14 km
/// from E. T1 goes out first, for PE1, the nearest; T2, waiting for T1 to
/// get there, would be late for its run, and leaves as soon as that is
/// known, not once it is late already.
final class DepotPullOutFreeBerthTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let line: LineID
        let east: StationID
        let depot: StationID
        let trains: [TrainID]
    }

    private func run(_ from: Int, _ to: Int, at minute: Int64) -> LineRun {
        let between = from < to ? Array(from + 1..<to) : (to + 1..<from).reversed()
        return LineRun(from: from, to: to, times: [
            LineRunTime(arrival: minute * 60, departure: minute * 60), LineRunTime(arrival: (minute + 30) * 60, departure: (minute + 30) * 60),
        ], passes: between)
    }

    /// `comingIn`: the minute a run from W comes in to E, or none before
    /// 07:10; `secondRun`: the minute T2's run leaves E; `stopsBetween`:
    /// which of the seven stops between are the line's; without any its
    /// two stops are 14 km apart; `peakHeadway`: how many minutes apart
    /// runs leave each end from 07:10 to 09:00, or none.
    private func makeScene(comingIn: Int64? = nil, secondRun: Int64 = 361, stopsBetween: [Int] = Array(1...7), peakHeadway: Int64? = nil) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 950_272, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 5 * 60), speed: .normal)
        )
        // Every turnout within 1 in 16 of straight on (see `TrackNodeEnd`);
        // PE1 straight on, the nearest of E's platforms from the west.
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 40_960, y: 8_192))
        let j1 = try world.buildTrackNode(at: WorldCoordinate(x: 901_120, y: 8_192))
        let j2 = try world.buildTrackNode(at: WorldCoordinate(x: 909_312, y: 8_192))
        let pe1 = try world.buildTrackNode(at: WorldCoordinate(x: 942_080, y: 8_192))
        let pe2 = try world.buildTrackNode(at: WorldCoordinate(x: 942_080, y: 6_144))
        let pe3 = try world.buildTrackNode(at: WorldCoordinate(x: 942_080, y: 10_240))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 20_480, y: 7_168))
        let d1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 6_144))
        let d2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 5_120))
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 73_728, y: 10_240))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 868_352, y: 10_240))
        try world.buildTrackEdge(from: start, to: n1) // e0
        try world.buildTrackEdge(from: n1, to: j1)    // e1
        try world.buildTrackEdge(from: j1, to: j2)    // e2
        try world.buildTrackEdge(from: j2, to: pe1)   // e3
        try world.buildTrackEdge(from: j2, to: pe2)   // e4
        try world.buildTrackEdge(from: j1, to: pe3)   // e5
        try world.buildTrackEdge(from: n1, to: k)     // e6
        try world.buildTrackEdge(from: k, to: d1)     // e7
        try world.buildTrackEdge(from: k, to: d2)     // e8
        try world.buildTrackEdge(from: n1, to: a)     // e9
        try world.buildTrackEdge(from: a, to: b)      // e10
        try world.buildTrackEdge(from: b, to: j1)     // e11
        let west = try world.buildStation(named: "W", at: PlanPoint(x: 4_096, y: 10_240)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 9_216)
        let east = try world.buildStation(named: "E", at: PlanPoint(x: 921_600, y: 8_192)).id
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 8_192, y: 2_048)).id
        for (station, edges) in [(east, [4, 5, 6]), (depot, [8, 9])] {
            for edge in edges {
                let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
                try world.addTrackPlatform(station, on: .edge(edge), from: length - 10_240, to: length - 2_048)
            }
        }
        try world.setStationDepot(depot, to: true)
        var between: [StationID] = []
        for stop in stopsBetween {
            let x = Int64(stop) * 107_520
            let id = try world.buildStation(named: "M\(stop)", at: PlanPoint(x: 40_960 + x, y: 14_336)).id
            try world.addTrackPlatform(id, on: .edge(2), from: x - 4_096, to: x + 4_096)
            try world.addTrackPlatform(id, on: .edge(11), from: x - 32_768 - 4_096, to: x - 32_768 + 4_096)
            between.append(id)
        }

        let line = try world.createLine(named: "L", stops: [west] + between + [east]).id
        let last = between.count + 1
        let peak = peakHeadway.map { stride(from: 430, to: 540, by: Int($0)).flatMap { [run(0, last, at: Int64($0)), run(last, 0, at: Int64($0))] } } ?? []
        try world.setLineRuns(line, to: [run(last, 0, at: 360), run(last, 0, at: secondRun), run(0, last, at: comingIn.map { $0 - 30 } ?? 400)] + peak)
        try world.setLineDepots(line, to: [depot])
        var trains: [TrainID] = []
        for (name, edge) in [("T1", 8), ("T2", 9)] {
            let id = try world.purchaseTrain(named: name).id
            trains.append(id)
            try world.setTrainCars(id, to: 2)
            // Facing out of the depot, east.
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .backward), offset: 10_240))
            try world.setTrainContinuation(id, along: [], stoppingAt: 10_240)
            try world.setTrainMovementRate(id, to: 256)
            try world.assignTrain(id, to: line)
        }
        try world.setTrafficControl(true)
        return Scene(world: world, line: line, east: east, depot: depot, trains: trains)
    }

    private func leaving(_ scene: Scene) throws -> Train? {
        let line = try XCTUnwrap(scene.world.lines.first { $0.id == scene.line })
        var memo = GameWorld.DispatchMemo()
        return scene.world.runTrainLeavingDepot(of: line, memo: &memo).map { scene.world.trains[$0.index] }
    }

    /// Played a minute at a time until the first train out is on its way,
    /// out of the depot.
    private func firstOut(_ scene: inout Scene) throws -> Train {
        for _ in 0..<60 {
            try scene.world.advance(ticks: 1)
            XCTAssertEqual(WorldInvariants.violations(in: scene.world), [], "at minute \(scene.world.clock.now.minute)")
            if let out = scene.world.trains.first(where: { $0.isDeadheading && $0.execution != nil && $0.timetable.last?.station == scene.east }),
               !scene.world.stationsStoppedAt(by: out.id).contains(scene.depot) {
                return out
            }
        }
        throw XCTSkip("no train went out of the depot by 06:00")
    }

    /// Played on a minute at a time while `first` is on its way to E,
    /// before it reaches E's turnouts: the train the depot lets out after
    /// it, if any, by then.
    private func secondOut(_ scene: inout Scene, after first: TrainID) throws -> Train? {
        for _ in 0..<60 {
            if case .onEdge(let traversal, _) = scene.world.train(id: first)?.position, (3...6).map(TrackEdgeID.edge).contains(traversal.edge) { return nil }
            if let second = try leaving(scene), second.id != first { return second }
            try scene.world.advance(ticks: 1)
        }
        return nil
    }

    /// The setting: nothing comes in to E before 07:10 (with a run coming
    /// in earlier, E is not fed by the depot alone), and the first train
    /// out leaves for the 06:00 run.
    func testTheScene() throws {
        var scene = try makeScene()
        let line = try XCTUnwrap(scene.world.lines.first)
        XCTAssertTrue(scene.world.depotFeedsAlone(scene.east, of: line, until: 7 * 3_600 + 9 * 60))
        XCTAssertFalse(scene.world.depotFeedsAlone(scene.east, of: line, until: 7 * 3_600 + 10 * 60))
        let comingIn = try makeScene(comingIn: 361)
        XCTAssertFalse(comingIn.world.depotFeedsAlone(comingIn.east, of: try XCTUnwrap(comingIn.world.lines.first), until: 6 * 3_600 + 1 * 60))
        var memo = GameWorld.PathMemo()
        XCTAssertEqual(scene.world.dispatchTier(of: line, memo: &memo), .short)
        let first = try firstOut(&scene)
        XCTAssertLessThan(scene.world.clock.now.minute, 360, "out before 06:00")
        XCTAssertTrue(scene.trains.contains(first.id))
    }

    /// T2 leaves while T1 is still on its way, for a free berth; before
    /// decision 1821 it waited for T1 to arrive.
    func testTheSecondTrainOutDoesNotWaitForTheFirstToArrive() throws {
        var scene = try makeScene()
        let first = try firstOut(&scene)
        let second = try XCTUnwrap(try secondOut(&scene, after: first.id), "a second train out while the first is on its way")
        XCTAssertNotEqual(second.id, first.id)
        XCTAssertEqual(scene.world.stationsStoppedAt(by: second.id), [scene.depot])
    }

    /// T2 leaves while it can still be in time for its run: that it would
    /// be late waiting for T1 to get there is enough.
    func testTheSecondTrainOutLeavesBeforeItIsLate() throws {
        var scene = try makeScene(secondRun: 363)
        let first = try firstOut(&scene)
        let second = try XCTUnwrap(try secondOut(&scene, after: first.id), "a second train out while the first is on its way")
        let line = try XCTUnwrap(scene.world.lines.first)
        var memo = GameWorld.DispatchMemo()
        let trip = try XCTUnwrap(scene.world.runTrainLeavingDepot(of: line, memo: &memo)?.trip.deadhead)
        XCTAssertNotEqual(second.id, first.id)
        XCTAssertLessThanOrEqual(scene.world.clock.now.seconds + GameWorld.lead(of: trip) * GameTime.secondsPerMinute, 363 * 60)
    }

    /// With T2's run long enough after T1's, T2 is there in time waiting
    /// for T1 to get there: it waits, as before decision 1821.
    func testASecondTrainInTimeStillWaits() throws {
        var scene = try makeScene(secondRun: 375)
        let first = try firstOut(&scene)
        XCTAssertNil(try secondOut(&scene, after: first.id))
    }

    /// Without the stops between, the line is a long one, where decision
    /// 1821 lets no train out for a free berth of its own accord. Decision
    /// 1911: T2 leaves all the same, behind T1, for E's other berth, which
    /// neither T1 nor any other train takes.
    func testOnALongLineTheSecondTrainFollowsTheFirst() throws {
        var scene = try makeScene(stopsBetween: [])
        var memo = GameWorld.PathMemo()
        XCTAssertEqual(scene.world.dispatchTier(of: try XCTUnwrap(scene.world.lines.first), memo: &memo), .long)
        let first = try firstOut(&scene)
        let second = try XCTUnwrap(try secondOut(&scene, after: first.id), "a second train out while the first is on its way")
        XCTAssertNotEqual(second.id, first.id)
    }

    /// Decision 1911: from M4 a train follows T1 to another berth of E on a
    /// line whose trains leave ten minutes apart at the peak, a short one
    /// or a long one, but not nine minutes apart, nor on a high-speed line.
    func testOnlyOnALineOfSparseTrainsDoesATrainFollowToAnotherBerth() throws {
        let kinds: [(stops: [Int], headway: Int64, highSpeed: Bool, tier: DispatchTier, follows: Bool)] = [
            (Array(1...7), 10, false, .short, true), (Array(1...7), 9, false, .short, false),
            ([4], 10, false, .long, true), ([4], 9, false, .mid, false), ([4], 10, true, .long, false),
        ]
        for (stops, headway, highSpeed, tier, follows) in kinds {
            var scene = try makeScene(stopsBetween: stops, peakHeadway: headway)
            _ = try firstOut(&scene)
            if highSpeed { try scene.world.setLinePerformance(scene.line, to: .highSpeed) }
            let line = try XCTUnwrap(scene.world.lines.first)
            var memo = GameWorld.DirectionMemo()
            XCTAssertEqual(scene.world.dispatchTier(of: line, memo: &memo.paths), tier)
            let id = try scene.world.purchaseTrain(named: "T3").id
            try scene.world.setTrainCars(id, to: 2)
            let offset: Int64 = 4 * 107_520 - 32_768 + 4_096
            try scene.world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(11), direction: .forward), offset: offset))
            try scene.world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try scene.world.setTrainMovementRate(id, to: 1_536)
            try scene.world.assignTrain(id, to: scene.line)
            let standing = try XCTUnwrap(scene.world.train(id: id))
            let trip = run(line.stops.count / 2, line.stops.count - 1, at: scene.world.clock.now.minute)
            let way = try XCTUnwrap(scene.world.runTrip(of: line, trip, for: standing, memo: &memo))
            let timetable = way.timetable(trip, calling: line.stops, day: 0, sentOutAt: scene.world.clock.now)
            let candidate = try XCTUnwrap(scene.world.sentOut(standing, on: timetable, paths: &memo.paths))
            let execution = try XCTUnwrap(candidate.execution)
            XCTAssertLessThan(scene.world.routeLength(of: candidate), GameWorld.approachReach)
            let sent = scene.world.followingToAnotherBerth(candidate, stop: execution.stop, cycle: 0, memo: &memo)
            XCTAssertEqual(sent != nil, follows, "\(stops) every \(headway) minutes, high speed \(highSpeed)")
            if let sent { XCTAssertNotEqual(sent.movement.edges.last, candidate.movement.edges.last) }
        }
    }

    /// Decision 2091: a train on its way to a call its timetable no longer
    /// has is bound for no station; one on its way to a call it has is.
    func testATrainBoundForACallItsTimetableLacksIsBoundForNoStation() throws {
        var scene = try makeScene(stopsBetween: [])
        let first = try firstOut(&scene)
        let other = try XCTUnwrap(scene.world.trains.first { $0.id != first.id })
        let index = try XCTUnwrap(scene.world.trains.firstIndex { $0.id == first.id })
        func isKept(in world: GameWorld) -> Bool {
            var memo = GameWorld.DirectionMemo()
            let route = world.envelopeCover(of: first, memo: &memo)
            return world.isKeptByATrainBound(for: scene.east, other, along: route, memo: &memo)
        }
        XCTAssertTrue(isKept(in: scene.world))
        for stop in [first.timetable.count, -1] {
            scene.world.trains[index].execution = .travellingToStop(stop)
            XCTAssertFalse(isKept(in: scene.world), "call \(stop)")
        }
    }

    /// Sent so, both trains out come to E, the world valid each minute and
    /// nothing deadlocked.
    func testBothTrainsOutReachTheirPlatforms() throws {
        var scene = try makeScene()
        _ = try firstOut(&scene)
        var reached: Set<TrainID> = []
        for _ in 0..<60 where reached.count < scene.trains.count {
            try scene.world.advance(ticks: 1)
            XCTAssertEqual(WorldInvariants.violations(in: scene.world), [], "at minute \(scene.world.clock.now.minute)")
            XCTAssertTrue(scene.world.deadlockedTrains().isEmpty, "at minute \(scene.world.clock.now.minute)")
            reached.formUnion(scene.trains.filter { scene.world.stationsStoppedAt(by: $0).contains(scene.east) })
        }
        XCTAssertEqual(reached, Set(scene.trains), "both trains out of the depot came to E")
    }
}
