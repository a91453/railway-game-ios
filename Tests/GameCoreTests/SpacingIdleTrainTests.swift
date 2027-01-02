@testable import GameCore
import XCTest

/// Decision 2606: with traffic control off, a train coming in is not kept
/// short of track only by one that stands there without a service.
/// ``GameWorld/heldUp(_:within:near:ways:yielding:waiving:)`` has always let
/// it in (the one standing would never clear it), but
/// ``GameWorld/assessSpacing(from:memo:)`` stopped it short of that track
/// every minute, for good, and named no train that it waited for.
///
/// Three links end to end: West on the first, Main on the second. B runs
/// from West to Main at 06:00; A stands at Main, its service over, facing
/// West.
final class SpacingIdleTrainTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let a: TrainID
        let b: TrainID
        let main: StationID
    }

    private func makeScene(atMainServes: Bool = false) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 100_352, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 5 * 60 + 58), speed: .normal)
        )
        let nodes = try [2_048, 32_768, 65_536, 98_304].map { try world.buildTrackNode(at: WorldCoordinate(x: Int64($0), y: 8_192)) }
        let edges = try zip(nodes, nodes.dropFirst()).map { try world.buildTrackEdge(from: $0, to: $1) }
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 15_000, y: 12_288)).id
        let main = try world.buildStation(named: "Main", at: PlanPoint(x: 48_000, y: 12_288)).id
        try world.addTrackPlatform(west, on: edges[0], from: 8_192, to: 20_480)
        try world.addTrackPlatform(main, on: edges[1], from: 8_192, to: 20_480)
        try world.setTrafficControl(false)
        func run(_ from: Int, _ to: Int, at minute: Int64) -> LineRun {
            LineRun(from: from, to: to, times: [minute * 60, (minute + 8) * 60].map { LineRunTime(arrival: $0, departure: $0) })
        }
        let line = try world.createLine(named: "Local", stops: [west, main]).id
        try world.setLinePerformance(line, to: TrainPerformance(acceleration: 125, braking: 100, topSpeed: 8))
        try world.setLineRuns(line, to: [run(0, 1, at: 360)])
        var ids: [TrainID] = []
        for (name, edge, direction) in [("A", edges[1], TrackEdgeDirection.backward), ("B", edges[0], .forward)] {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            let length = try XCTUnwrap(world.trackEdge(edge)?.length)
            let offset: Int64 = direction == .forward ? 20_480 : length - 8_192
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: direction), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            ids.append(id)
        }
        return Scene(world: world, a: ids[0], b: ids[1], main: main)
    }

    /// B sets off at 06:00 and may go on onto the track A stands on.
    func testAnIdleTrainDoesNotStopTheOneComingIn() throws {
        var scene = try makeScene()
        for _ in 0..<3 { try scene.world.advance(ticks: 1) }
        let a = try XCTUnwrap(scene.world.train(id: scene.a)), b = try XCTUnwrap(scene.world.train(id: scene.b))
        XCTAssertNil(a.execution)
        XCTAssertGreaterThan(a.movement.rate, 0, "its service over, it keeps its rate")
        guard case .travellingToStop(1, _)? = b.execution else { return XCTFail("B is on its way: \(String(describing: b.execution))") }
        var reached = false
        for _ in 0..<30 {
            var memo = GameWorld.DirectionMemo()
            var asked = scene.world
            asked.spacingAllowances = [:]
            asked.assessSpacing(from: asked.clock.now, memo: &memo)
            if case .travellingToStop? = scene.world.train(id: scene.b)?.execution {
                XCTAssertGreaterThan(try XCTUnwrap(asked.spacingAllowances[scene.b]).left, 0, "at \(scene.world.clock.now.seconds / 60)")
            }
            XCTAssertEqual(scene.world.spacingDeadlock(), [:])
            try scene.world.advance(ticks: 1)
            if scene.world.stationsStoppedAt(by: scene.b) == [scene.main] { reached = true }
        }
        XCTAssertTrue(reached, "B came to Main: \(String(describing: scene.world.train(id: scene.b)?.position))")
        XCTAssertNil(scene.world.train(id: scene.b)?.execution, "its run is over")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// A minute in one step is sixty one-second steps (decision 37).
    func testAMinuteInOneStepIsSixtyOneSecondSteps() throws {
        var whole = try makeScene().world
        var seconds = whole
        seconds.setSpeed(.x10)
        for minute in 1...20 {
            try whole.advance(ticks: 1)
            try seconds.advance(ticks: 60)
            XCTAssertEqual(whole.trains, seconds.trains, "minute \(minute)")
        }
    }

    /// One that has a service still keeps the other off the track it is on:
    /// only a train without one is let past.
    func testATrainWithAServiceStillKeepsTheOtherOff() throws {
        var scene = try makeScene()
        for _ in 0..<3 { try scene.world.advance(ticks: 1) }
        let index = try XCTUnwrap(scene.world.trains.firstIndex { $0.id == scene.a })
        let other = try XCTUnwrap(scene.world.train(id: scene.b))
        scene.world.trains[index].timetable = other.timetable.reversed()
        scene.world.trains[index].execution = .waitingAtStop(0, cycle: 0)
        for _ in 0..<12 {
            var memo = GameWorld.DirectionMemo()
            scene.world.spacingAllowances = [:]
            let now = scene.world.clock.now
            scene.world.assessSpacing(from: now, memo: &memo)
            _ = scene.world.moveTrains(from: now, for: 60, memo: &memo)
        }
        guard case .onEdge(let traversal, _)? = scene.world.train(id: scene.b)?.position else { return XCTFail("B is on the track") }
        XCTAssertEqual(traversal.edge, .edge(1), "short of A's track")
    }
}
