import Foundation
@testable import GameCore
import XCTest

/// Decision 1249 (KAGOSHIMA-DEPOT-THROAT-LOCK): under traffic control with
/// block sections, an empty train out of a depot for a run from a terminus
/// holds only to the terminus's throat until it reaches the home signal
/// (``GameWorld/homeLimit(of:_:)``), as a service does, instead of taking
/// the throat as soon as its way is free, so a service standing at the
/// terminus due out first can leave. Without block sections nothing
/// changes.
///
///   Bu ──────────────── X2a ── X2b ──── Eu   (C's platform 1 before Eu)
///                       /         \
///   Bd ── J ───────── X1a          X1b ── Ed (C's platform 2 before Ed)
///        /
///   D ── K ── k2                              (the depot's lead)
///
/// The down line joins the up line at X2a; one track goes on to X2b, where
/// C's two platforms part. S stands at C's platform 2, due out for B at
/// 10:05 over X2b and X2a; T, in the depot, is sent out for C's 10:12 run,
/// into platform 1 over X2a and X2b.
final class PullOutHomeSignalTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let c: StationID
        let s: TrainID
        let t: TrainID
    }

    /// When S's run leaves C, in minutes.
    private static let sLeaves: Int64 = 605

    private func makeScene(blockSections: Bool = true) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 590), speed: .normal)
        )
        func node(_ x: Int64, _ y: Int64) throws -> TrackNodeID { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        // Every turnout within 1 in 16 of straight on (see `TrackNodeEnd`).
        let bd = try node(1_024, 8_192), j = try node(50_176, 8_192), x1a = try node(150_000, 8_192)
        let bu = try node(1_024, 9_216), x2a = try node(167_000, 9_216), x2b = try node(173_000, 9_216), eu = try node(210_000, 9_216)
        let x1b = try node(190_000, 8_192), ed = try node(210_000, 8_192)
        let k2 = try node(33_792, 7_168), k = try node(17_408, 6_144), d = try node(1_024, 6_144)
        try world.buildTrackEdge(from: bd, to: j)     // e1
        try world.buildTrackEdge(from: j, to: x1a)    // e2
        try world.buildTrackEdge(from: x1a, to: x2a)  // e3: onto the single track in
        try world.buildTrackEdge(from: bu, to: x2a)   // e4: the up line
        try world.buildTrackEdge(from: x2a, to: x2b)  // e5: the single track
        try world.buildTrackEdge(from: x2b, to: eu)   // e6: C's platform 1
        try world.buildTrackEdge(from: x2b, to: x1b)  // e7
        try world.buildTrackEdge(from: x1b, to: ed)   // e8: C's platform 2
        try world.buildTrackEdge(from: k2, to: j)     // e9
        try world.buildTrackEdge(from: k, to: k2)     // e10
        try world.buildTrackEdge(from: k, to: d)      // e11: the depot's siding
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 12_288)).id
        try world.addTrackPlatform(b, on: .edge(4), from: 1_024, to: 9_216)
        let c = try world.buildStation(named: "C", at: PlanPoint(x: 200_000, y: 12_288)).id
        let platform1 = try XCTUnwrap(world.trackEdge(.edge(6))?.length)
        try world.addTrackPlatform(c, on: .edge(6), from: platform1 - 10_240, to: platform1 - 2_048)
        let platform2 = try XCTUnwrap(world.trackEdge(.edge(8))?.length)
        try world.addTrackPlatform(c, on: .edge(8), from: platform2 - 10_240, to: platform2 - 2_048)
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 4_096, y: 2_048)).id
        let siding = try XCTUnwrap(world.trackEdge(.edge(11))?.length)
        try world.addTrackPlatform(depot, on: .edge(11), from: siding - 10_240, to: siding - 2_048)
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "L", stops: [b, c]).id
        func time(_ minute: Int64) -> LineRunTime { LineRunTime(arrival: minute * 60, departure: minute * 60) }
        try world.setLineRuns(line, to: [
            LineRun(from: 1, to: 0, times: [time(Self.sLeaves), time(Self.sLeaves + 20)]),
            LineRun(from: 1, to: 0, times: [time(612), time(632)]),
        ])
        try world.setLineDepots(line, to: [depot])
        func train(_ name: String, on edge: Int, at offset: Int64) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 256)
            // A tram's pace, so T holds C's single track for minutes.
            try world.setTrainPerformance(id, to: TrainPerformance(acceleration: 1500, braking: 2500, topSpeed: 20))
            try world.assignTrain(id, to: line)
            return id
        }
        let s = try train("S", on: 8, at: platform2 - 2_048)
        let t = try train("T", on: 11, at: siding - 2_048)
        try world.setTrafficControl(true)
        world.setBlockSections(blockSections)
        return Scene(world: world, c: c, s: s, t: t)
    }

    /// The minute S left C (or `nil`), and whether T came to C, playing
    /// half an hour.
    private func play(_ scene: inout Scene, trace: Bool = false) throws -> (sLeft: Int64?, tArrived: Bool) {
        var sLeft: Int64?, tArrived = false
        for _ in 0..<30 {
            try scene.world.advance(ticks: 1)
            if sLeft == nil, !scene.world.stationsStoppedAt(by: scene.s).contains(scene.c) { sLeft = scene.world.clock.now.minute }
            if scene.world.stationsStoppedAt(by: scene.t).contains(scene.c) { tArrived = true }
            if trace {
                func at(_ id: TrainID) -> String {
                    guard let train = scene.world.train(id: id) else { return "?" }
                    let place = if case .onEdge(let traversal, let offset)? = train.position { "\(traversal.edge)\(traversal.direction == .forward ? "+" : "-")@\(offset)" } else { "-" }
                    return "\(place) \(String(describing: train.execution)) held \(train.reservation.count)"
                }
                print("TRACE \(scene.world.clock.now.minute) S \(at(scene.s)) | T \(at(scene.t))")
            }
        }
        return (sLeft, tArrived)
    }

    /// With block sections S leaves C on time: T, coming out of the depot,
    /// leaves C's throat free until it comes to the home signal, and then
    /// comes in.
    func testTheServiceDueOutLeavesBeforeTheEmptyTrainTakesTheThroat() throws {
        var scene = try makeScene()
        let played = try play(&scene, trace: ProcessInfo.processInfo.environment["PULL_OUT_HOME_TRACE"] != nil)
        let left = try XCTUnwrap(played.sLeft, "S left C")
        XCTAssertLessThanOrEqual(left, Self.sLeaves + 1, "S left C on time")
        XCTAssertTrue(played.tArrived, "T came to C")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Minute by minute and in one batch end alike.
    func testABatchEndsWhereMinutesDo() throws {
        let scene = try makeScene()
        var single = scene.world
        for _ in 0..<30 { try single.advance(ticks: 1) }
        var batched = scene.world
        try batched.advance(ticks: 30)
        XCTAssertEqual(batched, single)
    }
}
