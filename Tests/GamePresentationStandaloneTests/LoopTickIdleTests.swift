import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2611: at 1×, the ticks between one second and the next keep what the last one read of the
/// world; the trains a tick leaves where they were keep their bodies.
@MainActor
final class LoopTickIdleTests: XCTestCase {
    /// Two trains on one single track, each bound for where the other stands, and one on a track of its own.
    private func world() throws -> GameWorld {
        var world = try makeWorld(width: 36_864, height: 16_384, balance: 100_000_000, speed: .paused)
        func track(y: Int64, _ name: String, trains: Int) throws {
            let nodes = try [1_024, 9_216, 25_600, 33_792].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
            let edges = try (0..<3).map { try world.buildTrackEdge(from: nodes[$0], to: nodes[$0 + 1]) }
            let west = try world.buildStation(named: "\(name) West", at: PlanPoint(x: 3_072, y: y + 2_048)).id
            let east = try world.buildStation(named: "\(name) East", at: PlanPoint(x: 31_744, y: y + 2_048)).id
            try world.addTrackPlatform(west, on: edges[0], from: 1_024, to: 3_072)
            try world.addTrackPlatform(east, on: edges[2], from: 5_120, to: 7_168)
            for (edge, direction, stops) in [(edges[0], TrackEdgeDirection.forward, [west, east]), (edges[2], .backward, [east, west])].prefix(trains) {
                let train = try world.purchaseTrain(named: "\(name) \(direction)").id
                try world.setTrainCars(train, to: 2)
                try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: direction), offset: 3_072))
                try world.setTrainContinuation(train, along: [], stoppingAt: 3_072)
                try world.setTrainMovementRate(train, to: 1_024)
                try world.setTrainTimetable(train, to: stops.enumerated().map {
                    ScheduledStop(station: $0.element, arrival: GameTime(minutes: Int64($0.offset) * 4), departure: GameTime(minutes: Int64($0.offset) * 4))
                })
                try world.startTrainService(train)
            }
        }
        try track(y: 10_240, "Single", trains: 2)
        try track(y: 4_096, "Own", trains: 1)
        try world.setTrafficControl(true)
        // The trains are due from the start and leave, or find the track taken, within the minute.
        world.setSpeed(.x10)
        try world.advance(ticks: 45)
        world.setSpeed(.x1)
        return world
    }

    func testBetweenTwoSecondsTheReadingIsKeptAndAlwaysTheWorlds() async throws {
        let session = GameSession(world: try world())
        session.setMap3DOpen(true)
        _ = session.trafficOverlay
        await session.mapReadsSettled()
        var plain = session.world, kept = 0
        for number in 0..<400 {
            let tick = try XCTUnwrap(session.beginLoopTick())
            XCTAssertTrue(tick.previousTrafficIsOfWorld)
            let outcome = await tick.work()
            XCTAssertTrue(session.finish(tick, with: outcome))
            try plain.advance(ticks: 1)
            if session.world.isStill(since: tick.world) { kept += 1 }
            XCTAssertEqual(session.world, plain, "tick \(number)")
            XCTAssertEqual(session.trafficMemo?.revision, session.worldRevision)
            XCTAssertEqual(session.trafficOverlay, TrafficReading(world: plain, in: session.language).overlay, "tick \(number)")
            XCTAssertEqual(session.ticksRun, Int64(number + 1))
        }
        XCTAssertEqual(kept, 360, "nine of ten")
        XCTAssertFalse(session.trafficOverlay.waits.isEmpty, "one train waits for the other")
    }

    func testAReadingFromBeforeACommandIsNotKept() throws {
        let session = GameSession(world: try world())
        _ = session.trafficOverlay
        XCTAssertEqual(session.beginLoopTick()?.previousTrafficIsOfWorld, true)
        session.setTrafficControl(false)
        XCTAssertEqual(session.beginLoopTick()?.previousTrafficIsOfWorld, false)
    }

    func testASelectedTrainsWaitIsSaidOnAKeptReading() async throws {
        let session = GameSession(world: try world(), language: .traditionalChinese)
        for _ in 0..<400 { _ = await session.runLoopStep(ticks: 1) }
        let waiting = try XCTUnwrap(session.trafficOverlay.waits.first?.train)
        session.selectTrain(waiting)
        let before = session.world
        _ = await session.runLoopStep(ticks: 1)
        XCTAssertTrue(session.world.isStill(since: before))
        XCTAssertEqual(session.routeWaitText(of: waiting), session.world.routeWaitText(of: waiting, in: .traditionalChinese))
        XCTAssertNotNil(session.routeWaitText(of: waiting))
    }

    func testTheHeightsOfTheTrainsThatStayedAreThoseWorkedOutAgain() throws {
        var world = try world()
        world.setSpeed(.x10)
        var heights = Map3DTrains.Heights(world: world), moved = Set<TrainID>()
        for number in 0..<300 {
            let before = world
            try world.advance(ticks: 1)
            heights = heights.updated(from: before, to: world)
            let fresh = Map3DTrains.Heights(world: world)
            XCTAssertEqual(heights.bodies, fresh.bodies, "tick \(number)")
            XCTAssertEqual(heights.types, fresh.types)
            for train in world.trains {
                for body in fresh.bodies[train.id] ?? [] {
                    let (x, y) = (Double(body.x), Double(body.y))
                    XCTAssertEqual(heights.height(of: train.id, x: x, y: y, chainageFromHead: 100, window: 500),
                                   fresh.height(of: train.id, x: x, y: y, chainageFromHead: 100, window: 500))
                }
            }
            for (a, b) in zip(before.trains, world.trains) where a != b { moved.insert(a.id) }
        }
        XCTAssertFalse(moved.isEmpty)
    }
}
