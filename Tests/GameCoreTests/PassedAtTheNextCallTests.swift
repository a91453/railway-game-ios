@testable import GameCore
import XCTest

/// Decision 2354: a train of a high-speed line that a faster one would come
/// up with before its next call goes first all the same, and is passed in
/// its loop there, when waiting where it is would cost it more than the
/// faster one loses behind it. Decision 228 alone held it back a station
/// too early, and it ran minutes late.
///
///   P ──e1── J1 ── e2 (A, main) ── J2 ──e6── J3 ── e7 (B, main) ── J4 ──e11── Q
///             └─e3─ e4 (A, loop) ─e5─┘        └─e8─ e9 (B, loop) ─e10─┘
///
/// Edge `en` is `.edge(n)`. Local runs A (10:05) – B (10:10–10:13) – Q
/// (10:16); Express runs P – Q in seven minutes and passes A and B: more
/// than two minutes from P to A, and more than three from A to B.
final class PassedAtTheNextCallTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let local: TrainID, express: TrainID
        let b: StationID
    }

    /// `expressLeaves`: when Express leaves P, in seconds after 10:00.
    private func makeScene(expressLeaves: Int64, highSpeed: Bool) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 786_432, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
        )
        func node(_ x: Int64, _ y: Int64 = 8_192) throws -> TrackNodeID { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        // The edges are numbered as they are built; every turnout is within
        // 1 in 16 of straight on (see `TrackNodeEnd`).
        let p = try node(1_024), j1 = try node(225_280)
        try world.buildTrackEdge(from: p, to: j1)                 // e1
        let to = try node(307_200), l1 = try node(245_760, 7_168), l2 = try node(286_720, 7_168)
        for (a, b) in [(j1, to), (j1, l1), (l1, l2), (l2, to)] { try world.buildTrackEdge(from: a, to: b) }  // e2–e5
        let j3 = try node(552_960)
        try world.buildTrackEdge(from: to, to: j3)                // e6
        let j4 = try node(634_880), l3 = try node(573_440, 7_168), l4 = try node(614_400, 7_168)
        for (a, b) in [(j3, j4), (j3, l3), (l3, l4), (l4, j4)] { try world.buildTrackEdge(from: a, to: b) }  // e7–e10
        try world.buildTrackEdge(from: j4, to: node(778_240))     // e11
        func station(_ name: String, _ x: Int64) throws -> StationID { try world.buildStation(named: name, at: PlanPoint(x: x, y: 12_288)).id }
        let pStation = try station("P", 24_576), a = try station("A", 266_240), b = try station("B", 593_920), q = try station("Q", 706_560)
        func length(_ edge: Int) throws -> Int64 { try XCTUnwrap(world.trackEdge(.edge(edge))?.length) }
        func platform(_ station: StationID, _ edge: Int, endingAt end: Int64) throws { try world.addTrackPlatform(station, on: .edge(edge), from: end - 8_192, to: end) }
        try platform(pStation, 1, endingAt: 32_768)
        for (station, main, loop) in [(a, 2, 4), (b, 7, 9)] {
            try platform(station, main, endingAt: length(main) / 2 + 4_096)
            try platform(station, loop, endingAt: length(loop) / 2 + 4_096)
        }
        try platform(q, 11, endingAt: 81_920)
        try world.setTrafficControl(false)
        func at(_ second: Int64) -> LineRunTime { LineRunTime(arrival: 36_000 + second, departure: 36_000 + second) }
        func line(_ name: String, _ stops: [StationID], _ times: [LineRunTime]) throws -> LineID {
            let id = try world.createLine(named: name, stops: stops).id
            try world.setLinePerformance(id, to: highSpeed ? .highSpeed : .standard)
            try world.setLineRuns(id, to: [LineRun(from: 0, to: stops.count - 1, times: times)])
            return id
        }
        let localLine = try line("Local", [a, b, q], [at(300), LineRunTime(arrival: 36_600, departure: 36_780), at(960)])
        let expressLine = try line("Express", [pStation, q], [at(expressLeaves), at(expressLeaves + 420)])
        func train(_ name: String, on edge: Int, at offset: Int64, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            return id
        }
        let local = try train("L", on: 4, at: length(4) / 2 + 4_096, line: localLine)
        let express = try train("E", on: 1, at: 32_768, line: expressLine)
        return Scene(world: world, local: local, express: express, b: b)
    }

    /// The minute Local is first at B; whether at 10:06, a minute after its
    /// time, it still waits at the end of A's loop, short of the main; and
    /// whether Express was past B before Local left it.
    private func play(_ scene: Scene) throws -> (atB: Int64?, held: Bool, passedAtB: Bool) {
        var world = scene.world
        var atB: Int64?, held = false, passed = false
        for _ in 0..<20 {
            try world.advance(ticks: 1)
            let local = try XCTUnwrap(world.train(id: scene.local)), express = try XCTUnwrap(world.train(id: scene.express))
            if world.clock.now.minute == 606, case .onEdge(let traversal, _)? = local.position { held = traversal.edge == .edge(5) }
            guard world.stationsStoppedAt(by: scene.local) == [scene.b] else { continue }
            atB = atB ?? world.clock.now.minute
            if case .onEdge(let traversal, _)? = express.position, traversal.edge == .edge(11) { passed = true }
        }
        return (atB, held, passed)
    }

    /// Express would come up with Local just short of B: Local goes first,
    /// is there on time and is passed in B's loop.
    func testOnAHighSpeedLineItGoesFirstAndIsPassedAtItsNextCall() throws {
        let day = try play(makeScene(expressLeaves: 290, highSpeed: true))
        XCTAssertEqual(day.atB, 610)
        XCTAssertFalse(day.held)
        XCTAssertTrue(day.passedAtB)
    }

    /// On any other line it waits for Express, as before.
    func testOnAnyOtherLineItWaitsAsBefore() throws {
        XCTAssertTrue(try play(makeScene(expressLeaves: 290, highSpeed: false)).held)
    }

    /// Express right behind it loses more behind Local than Local loses
    /// waiting for it: Local waits, on a high-speed line too.
    func testItWaitsForOneRightBehindIt() throws {
        XCTAssertTrue(try play(makeScene(expressLeaves: 180, highSpeed: true)).held)
    }
}
