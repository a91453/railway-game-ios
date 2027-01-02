@testable import GameCore
import XCTest

/// Decision 2606: with traffic control off, a run waits for the platform it
/// is bound for (decision 228) only while that is due to come free within
/// ``GameWorld/platformHold``. Two ways it waited for good, and no warning
/// said so:
///
/// - the time the platform was due to come free had passed (the train on it
///   late), which was always "within fifteen minutes";
/// - the train on it had no more runs and was taken to leave for a depot in
///   five minutes, every minute anew, though every depot was full.
///
///   P1 (T) ──┐
///            j ──────── H ──────── D (depot, one siding)
///   P2 (T) ──┘
///
/// S stands at H for its run to T at 06:00; W1 and W2 stand on T's platforms.
final class PlatformHoldBoundTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let s: TrainID
        let w1: TrainID
        let w2: TrainID
        let t: StationID
        let depot: StationID
    }

    private func makeScene(depotFull: Bool) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 200_704, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 5 * 60 + 59), speed: .normal)
        )
        let p1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 9_216))
        let p2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 20_480, y: 8_192))
        let x = try world.buildTrackNode(at: WorldCoordinate(x: 102_400, y: 8_192))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 198_656, y: 8_192))
        for (from, to) in [(p1, j), (p2, j), (j, x), (x, east)] { try world.buildTrackEdge(from: from, to: to) }
        let t = try world.buildStation(named: "T", at: PlanPoint(x: 6_144, y: 12_288)).id
        let h = try world.buildStation(named: "H", at: PlanPoint(x: 71_680, y: 12_288)).id
        let d = try world.buildStation(named: "D", at: PlanPoint(x: 153_600, y: 12_288)).id
        for (station, edge, from, to) in [(t, 1, 2_048, 14_336), (t, 2, 2_048, 14_336), (h, 3, 40_960, 61_440), (d, 4, 50_176, 52_224)] {
            try world.addTrackPlatform(station, on: .edge(edge), from: Int64(from), to: Int64(to))
        }
        try world.setStationDepot(d, to: true)
        try world.setTrafficControl(false)
        let line = try world.createLine(named: "Local", stops: [h, t]).id
        try world.setLinePerformance(line, to: TrainPerformance(acceleration: 125, braking: 100, topSpeed: 8))
        try world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: [360, 366].map { LineRunTime(arrival: $0 * 60, departure: $0 * 60) })])
        try world.setLineDepots(line, to: [d])
        var ids: [TrainID] = []
        for (name, edge, direction, offset) in [
            ("S", 3, TrackEdgeDirection.backward, 40_960), ("W1", 1, .forward, 14_336), ("W2", 2, .forward, 14_336), ("F", 4, .forward, 52_224),
        ] where name != "F" || depotFull {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: direction), offset: Int64(offset)))
            try world.setTrainContinuation(id, along: [], stoppingAt: Int64(offset))
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            ids.append(id)
        }
        return Scene(world: world, s: ids[0], w1: ids[1], w2: ids[2], t: t, depot: d)
    }

    private func hasLeft(_ scene: Scene) -> Bool {
        guard case .onEdge(let traversal, let offset)? = scene.world.train(id: scene.s)?.position else { return false }
        return traversal.edge != .edge(3) || offset != 40_960
    }

    /// The depot full, a train no run takes stays where it is: it is not
    /// said to leave, and S, due out at 06:00, does not wait for it.
    func testAFullDepotIsNoWayOff() throws {
        var scene = try makeScene(depotFull: true)
        let w1 = try XCTUnwrap(scene.world.train(id: scene.w1))
        XCTAssertFalse(scene.world.depotHasRoom(scene.depot, for: w1))
        XCTAssertNil(scene.world.runLeaving(of: w1, at: scene.t, readyAt: scene.world.clock.now.seconds))
        XCTAssertNil(scene.world.runLeaving(of: w1, at: scene.t, readyAt: scene.world.clock.now.seconds + 600), "nor once it has come in")
        for _ in 0..<5 { try scene.world.advance(ticks: 1) }
        XCTAssertTrue(hasLeft(scene), "S left at 06:00: \(String(describing: scene.world.train(id: scene.s)?.execution))")
        for _ in 0..<25 { try scene.world.advance(ticks: 1) }
        XCTAssertEqual(scene.world.stationsStoppedAt(by: scene.s), [scene.t])
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// With room in the depot one of them leaves for it in five minutes, as
    /// before.
    func testADepotWithRoomIsAWayOff() throws {
        let scene = try makeScene(depotFull: false)
        let now = scene.world.clock.now.seconds
        let w1 = try XCTUnwrap(scene.world.train(id: scene.w1))
        XCTAssertEqual(scene.world.runLeaving(of: w1, at: scene.t, readyAt: now), now + GameWorld.depotLeaving)
    }

    /// The depot full, a train a later run takes is there until that run,
    /// however far off it is.
    func testWithTheDepotFullItStaysForItsNextRun() throws {
        var scene = try makeScene(depotFull: true)
        let line = try XCTUnwrap(scene.world.lines.first)
        let late = LineRun(from: 1, to: 0, times: [720, 726].map { LineRunTime(arrival: $0 * 60, departure: $0 * 60) })
        try scene.world.setLineRuns(line.id, to: line.runs + [late])
        let w1 = try XCTUnwrap(scene.world.train(id: scene.w1)), w2 = try XCTUnwrap(scene.world.train(id: scene.w2))
        let now = scene.world.clock.now.seconds
        XCTAssertEqual(scene.world.runLeaving(of: w1, at: scene.t, readyAt: now), 720 * 60)
        XCTAssertNotEqual(scene.world.runLeaving(of: w2, at: scene.t, readyAt: now), now + GameWorld.depotLeaving)
    }

    /// S late itself, for a long stay at a platform whose train was due out at
    /// 06:04: it waits until that time and the clearance after it, and a
    /// quarter of an hour more, no longer.
    func testAPlatformOverdueIsNotWaitedFor() throws {
        var scene = try makeScene(depotFull: false)
        var world = scene.world
        func stop(_ station: StationID, _ minute: Int64) -> ScheduledStop {
            ScheduledStop(station: station, arrival: GameTime(minutes: minute), departure: GameTime(minutes: minute))
        }
        let h = try XCTUnwrap(world.lines.first?.stops.first)
        for id in [scene.w1, scene.w2] {
            let index = try XCTUnwrap(world.trains.firstIndex { $0.id == id })
            world.trains[index].timetable = [stop(scene.t, 364), stop(h, 370)]
            world.trains[index].execution = .waitingAtStop(0, cycle: 0)
        }
        let index = try XCTUnwrap(world.trains.firstIndex { $0.id == scene.s })
        let long = ScheduledStop(station: scene.t, arrival: GameTime(minutes: 366), departure: GameTime(minutes: 440))
        world.trains[index].timetable = [stop(h, 360), long, stop(h, 450)]
        world.trains[index].execution = .travellingToStop(1, cycle: 0)
        world.trains[index].movement.edges = [.edge(1)]
        world.trains[index].movement.cursor = 0
        world.trains[index].movement.end = 2_048
        for (minute, waits) in [(Int64(361), true), (365, true), (366, true), (367, true), (381, true), (382, false), (420, false)] {
            world.clock = GameClock(now: GameTime(minutes: minute), speed: .normal)
            XCTAssertEqual(world.waitsForPlatform(world.trains[index]), waits, "at \(minute)")
        }
        scene.world = world
    }
}
