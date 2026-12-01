import Foundation
@testable import GameCore
import XCTest

/// Regression tests verifying that non-stopping trains passing a station with
/// side loops keep to the central through track even with `keepLeft` on, and
/// smoothly overtake stopping trains standing on the outer loop without
/// stalling at 0 km/h.
final class PassingLoopThroughTrackTests: XCTestCase {
    private func at(_ seconds: Int64, _ dwell: Int64 = 0) -> LineRunTime {
        LineRunTime(arrival: seconds, departure: seconds + dwell)
    }

    /// 4-track intermediate station (`Middle` with outer loop `e11-e12-e13` on
    /// the left of straight eastbound main `e3`, `keepLeft = true`,
    /// `trafficControl = true`, `blockSections = true`):
    /// - A passing express (`West -> East`) takes the central through track `e3`,
    ///   never bending into the outer loop `e12`.
    /// - A stopping train calls at `Middle` on the outer loop `e12`.
    /// - The express smoothly overtakes the stopping train at `Middle` without
    ///   stalling at 0 km/h mid-run.
    func testExpressPassesFourTrackStationOnCentralThroughTrackAndOvertakesWithoutStalling() throws {
        var (world, line, ids) = try LocalPassTests.world()
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        world.setCurveSpeedLimits(true)

        // Check topological side-loop detection directly.
        XCTAssertTrue(world.isPassingLoop(edge: .edge(12)), "outer loop e12 is detected as a passing loop")
        XCTAssertFalse(world.isPassingLoop(edge: .edge(3)), "central through track e3 is not a passing loop")
        XCTAssertFalse(world.isPassingLoop(edge: .edge(7)), "westbound main e7 is not a passing loop")

        // Route preference puts calling trains at Middle onto the outer loop e12 (as acquired THSR does).
        let middleLoop = try XCTUnwrap(world.network.platforms(of: ids[2]).first { $0.edge == .edge(12) })
        try world.setLineRoutePreferences(line, to: [LineRoutePreference(from: 1, to: 2, platform: middleLoop)])

        // Direct path query: West -> East skips Middle on e3, never e12; exact geometric distance preserved.
        let fromWest = TrainPosition.onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 14_336)
        let expressPath = try XCTUnwrap(world.path(from: fromWest, toStation: ids[4], length: 0))
        XCTAssertTrue(expressPath.traversals.contains { $0.edge == .edge(3) }, "passing express takes central through track e3")
        XCTAssertFalse(expressPath.traversals.contains { $0.edge == .edge(12) }, "passing express does not bend into outer loop e12")

        // Exact geometric distance matches edge lengths along traversals.
        let expectedDist = world.network.edge(.edge(1))!.length - 14_336
            + expressPath.traversals.dropLast().reduce(Int64(0)) { $0 + world.network.edge($1.edge)!.length }
            + (expressPath.end ?? world.network.edge(expressPath.traversals.last!.edge)!.length)
        XCTAssertEqual(expressPath.distance, expectedDist)

        // Run a stopping local (calling at Middle 00:10..00:13) and a passing express behind it
        // (leaving West at 00:06:30, passing Middle around 00:11 while local dwells on e12).
        try world.setLineRuns(line, to: [
            LineRun(from: 0, to: 4, times: [at(180), at(360, 60), at(600, 180), at(960, 60), at(1_200)]),
            LineRun(from: 0, to: 4, times: [at(390), at(990)], passes: [1, 2, 3]),
        ])
        let local = try world.purchaseTrain(named: "Local").id
        let express = try world.purchaseTrain(named: "Express").id
        for (id, edge) in [(local, TrackEdgeID.edge(1)), (express, TrackEdgeID.edge(6))] {
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 14_336))
            try world.setTrainContinuation(id, along: [], stoppingAt: 14_336)
            try world.setTrainMovementRate(id, to: 1_024)
            try world.assignTrain(id, to: line)
        }
        world.setSpeed(.x1)

        var expressEdges: Set<TrackEdgeID> = []
        var localAtMiddle: Set<TrackEdgeID> = []
        var expressZeroStalls = 0
        var expressArrived: Int?
        var localArrived: Int?

        for second in 1...1_500 {
            try world.advance(ticks: 10)
            let exp = world.train(id: express)!
            let loc = world.train(id: local)!
            if case .onEdge(let t, _)? = exp.position {
                expressEdges.insert(t.edge)
                if case .travellingToStop = exp.execution,
                   let dep = exp.times?.departure, world.clock.now.seconds > dep.seconds + 5,
                   exp.times?.run == nil {
                    expressZeroStalls += 1
                }
            }
            if world.isStopped(loc, at: ids[2]), case .onEdge(let t, _)? = loc.position {
                localAtMiddle.insert(t.edge)
            }
            if expressArrived == nil, world.isStopped(exp, at: ids[4]), exp.execution == nil { expressArrived = second }
            if localArrived == nil, world.isStopped(loc, at: ids[4]), loc.execution == nil { localArrived = second }
        }

        XCTAssertEqual(localAtMiddle, [.edge(12)], "stopping train calls on Middle's outer loop")
        XCTAssertTrue(expressEdges.contains(.edge(3)), "express passes Middle on central through track e3")
        XCTAssertFalse(expressEdges.contains(.edge(12)), "express never enters Middle's outer loop e12")
        XCTAssertEqual(expressZeroStalls, 0, "express never stalls at 0 km/h while overtaking")
        let fast = try XCTUnwrap(expressArrived, "express reached East")
        let slow = try XCTUnwrap(localArrived, "local reached East")
        XCTAssertLessThan(fast, slow, "express overtook local at Middle and arrived East first")
    }

    /// 6-track station with nested inner and outer passing loops on the left
    /// (like THSR Taichung): a passing train takes the central through track
    /// and incurs zero spurious `keepLeftMargin` penalty against the
    /// opposite-direction track.
    func testExpressPassesSixTrackNestedLoopsOnCentralThroughTrack() throws {
        var (world, _, ids) = try LocalPassTests.world()
        try world.setTrafficControl(true)
        // Add a second outer loop north of Middle's existing loop (nested at y=1024, branching outside nodes 3..4).
        // Split e2 and e4 to create outer turnout nodes, then attach outer loop e16-e17-e18.
        let nOuterIn = try world.splitTrackEdge(.edge(2), at: 350_000)
        let nOuterOut = try world.splitTrackEdge(.edge(4), at: 19_648)
        let lOuter1 = try world.buildTrackNode(at: WorldCoordinate(x: 400_384, y: 1_024))
        let lOuter2 = try world.buildTrackNode(at: WorldCoordinate(x: 440_320, y: 1_024))
        _ = try world.buildTrackEdge(from: nOuterIn, to: lOuter1, curve: .cubic(PlanPoint(x: 390_000, y: 8_192), PlanPoint(x: 390_000, y: 1_024)))
        let outerLoopEdge = try world.buildTrackEdge(from: lOuter1, to: lOuter2)
        _ = try world.buildTrackEdge(from: lOuter2, to: nOuterOut, curve: .cubic(PlanPoint(x: 450_000, y: 1_024), PlanPoint(x: 450_000, y: 8_192)))
        try world.addTrackPlatform(ids[2], on: outerLoopEdge, from: 8_192, to: 20_480)

        XCTAssertTrue(world.isPassingLoop(edge: .edge(12)), "inner loop is a passing loop")
        XCTAssertTrue(world.isPassingLoop(edge: outerLoopEdge), "outer nested loop is a passing loop")
        XCTAssertFalse(world.isPassingLoop(edge: .edge(3)), "central through track is not a passing loop")

        // From West's south platform (e6), express must still cross over onto the eastbound north main
        // and pass Middle on central through track e3 (never south track e7, never inner loop, never outer loop).
        let fromSouth = TrainPosition.onEdge(TrackTraversal(edge: .edge(6), direction: .forward), offset: 14_336)
        let path = try XCTUnwrap(world.path(from: fromSouth, toStation: ids[4], length: 0))
        let edges = Set(path.traversals.map(\.edge))
        XCTAssertTrue(edges.contains(.edge(3)), "takes central through track e3 through 6-track station")
        XCTAssertFalse(edges.contains(.edge(12)), "avoids inner loop")
        XCTAssertFalse(edges.contains(outerLoopEdge), "avoids outer loop")
        XCTAssertFalse(edges.contains(.edge(7)), "does not cross onto opposing south track")
    }

    /// When the central through track is closed, a passing train still falls
    /// back cleanly to the side loop instead of becoming unroutable.
    func testPassingExpressFallsBackToLoopWhenThroughTrackIsClosed() throws {
        var (world, _, ids) = try LocalPassTests.world()
        try world.setTrafficControl(true)
        try world.closeTrack(.edge(3))
        let fromWest = TrainPosition.onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 14_336)
        let path = try XCTUnwrap(world.path(from: fromWest, toStation: ids[4], length: 0))
        XCTAssertTrue(path.traversals.contains { $0.edge == .edge(12) }, "falls back to outer loop when through track is closed")
        XCTAssertFalse(path.traversals.contains { $0.edge == .edge(3) })
    }

    /// Batch vs second-by-second determinism holds for through-track overtakes.
    func testBatchMatchesSecondBySecondForThroughTrackOvertake() throws {
        var (start, line, ids) = try LocalPassTests.world()
        try start.setTrafficControl(true)
        start.setBlockSections(true)
        start.setCurveSpeedLimits(true)
        let middleLoop = try XCTUnwrap(start.network.platforms(of: ids[2]).first { $0.edge == .edge(12) })
        try start.setLineRoutePreferences(line, to: [LineRoutePreference(from: 1, to: 2, platform: middleLoop)])
        try start.setLineRuns(line, to: [
            LineRun(from: 0, to: 4, times: [at(180), at(360, 60), at(600, 180), at(960, 60), at(1_200)]),
            LineRun(from: 0, to: 4, times: [at(390), at(990)], passes: [1, 2, 3]),
        ])
        for (name, edge) in [("Local", TrackEdgeID.edge(1)), ("Express", TrackEdgeID.edge(6))] {
            let id = try start.purchaseTrain(named: name).id
            try start.setTrainCars(id, to: 2)
            try start.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 14_336))
            try start.setTrainContinuation(id, along: [], stoppingAt: 14_336)
            try start.setTrainMovementRate(id, to: 1_024)
            try start.assignTrain(id, to: line)
        }
        start.setSpeed(.x1)

        var single = start
        for _ in 0..<1_200 { try single.advance(ticks: 10) }
        var batched = start
        try batched.advance(ticks: 12_000)
        XCTAssertEqual(batched, single)
    }
}
