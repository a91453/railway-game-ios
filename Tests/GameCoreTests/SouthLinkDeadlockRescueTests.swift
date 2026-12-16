@testable import GameCore
import XCTest

/// Decision 1601: the three dispatch fixes the South-Link Line needed for
/// its two days without a deadlock, alone and with the Taitung Line:
/// 1. ``GameWorld/opposingApproachCutOff(by:routeStretches:memo:)`` holds a
///    departure standing on the berth an opposing long-leg train is bound
///    for, rather than letting it meet that train head-on on the single
///    line (the train turns to the station's other platform).
/// 2. ``GameWorld/runTrainEmptyToDepot(in:memo:)`` also sends in a train
///    standing on the way of an empty run through its station to a depot
///    past it.
/// 3. ``GameWorld/berthChange(memo:)`` turns a train to a free platform
///    another train is bound for that comes behind it.
final class SouthLinkDeadlockRescueTests: XCTestCase {
    /// W (berths A and B, one station) — 24 km of single line — X, where
    /// it parts into two 24 km tracks, to EA and to EB. `east` stands at
    /// W's berth A, due out for EA at 10:02; `west` leaves EB for W at
    /// 10:00, its route ending at berth A. West's moving window stays on
    /// its own track while east would set off, so nothing either holds
    /// keeps east in: only the opposing train coming at it.
    private func makeBerthScene() throws -> (world: GameWorld, east: TrainID, west: TrainID, berthA: TrackEdgeID, berthB: TrackEdgeID, w: StationID, ea: StationID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 4_096_000, height: 65_536),
            economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 599), speed: .normal)
        )
        let w = try world.buildTrackNode(at: WorldCoordinate(x: 160_000, y: 32_768))
        let x = try world.buildTrackNode(at: WorldCoordinate(x: 1_700_000, y: 32_768))
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 146_000, y: 32_256))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 146_000, y: 33_280))
        let ea = try world.buildTrackNode(at: WorldCoordinate(x: 3_240_000, y: 16_384))
        let eb = try world.buildTrackNode(at: WorldCoordinate(x: 3_240_000, y: 49_152))
        let eaEnd = try world.buildTrackNode(at: WorldCoordinate(x: 3_368_000, y: 16_384))
        let ebEnd = try world.buildTrackNode(at: WorldCoordinate(x: 3_368_000, y: 49_152))
        let berthA = try world.buildTrackEdge(from: a, to: w)
        let berthB = try world.buildTrackEdge(from: b, to: w)
        _ = try world.buildTrackEdge(from: w, to: x)
        _ = try world.buildTrackEdge(from: x, to: ea)
        _ = try world.buildTrackEdge(from: x, to: eb)
        let eaBerth = try world.buildTrackEdge(from: ea, to: eaEnd)
        let ebBerth = try world.buildTrackEdge(from: eb, to: ebEnd)
        let sW = try world.buildStation(named: "W", at: PlanPoint(x: 150_000, y: 24_576)).id
        let sEa = try world.buildStation(named: "EA", at: PlanPoint(x: 3_300_000, y: 8_192)).id
        let sEb = try world.buildStation(named: "EB", at: PlanPoint(x: 3_300_000, y: 57_344)).id
        for (station, edge) in [(sW, berthA), (sW, berthB), (sEa, eaBerth), (sEb, ebBerth)] {
            let length = try XCTUnwrap(world.trackEdge(edge)?.length)
            try world.addTrackPlatform(station, on: edge, from: 2_048, to: length - 2_048)
        }
        let lineEast = try world.createLine(named: "East", stops: [sW, sEa]).id
        try world.setLineRuns(lineEast, to: [LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: 602 * 60, departure: 602 * 60),
            LineRunTime(arrival: 640 * 60, departure: 640 * 60),
        ])])
        let lineWest = try world.createLine(named: "West", stops: [sEb, sW]).id
        try world.setLineRuns(lineWest, to: [LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: 600 * 60, departure: 600 * 60),
            LineRunTime(arrival: 640 * 60, departure: 640 * 60),
        ])])
        func train(_ name: String, edge: TrackEdgeID, direction: TrackEdgeDirection, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            let length = try XCTUnwrap(world.trackEdge(edge)?.length)
            let offset = direction == .forward ? Int64(10_240) : length - 10_240
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: direction), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            return id
        }
        let east = try train("E", edge: berthA, direction: .forward, line: lineEast)
        let west = try train("W", edge: ebBerth, direction: .backward, line: lineWest)
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        return (world, east, west, berthA, berthB, sW, sEa)
    }

    /// East's departure at 10:04, west on its way since 10:00 with its
    /// moving window still on its own track and its route ending at berth
    /// A, where east stands (as a route taken while A was free, before
    /// east came in, ends there): east waits for west, rather than setting
    /// off to meet it head-on on the single line, as 441 and 422 met
    /// between Fangshan and Fangye. Before decision 1601 standing on
    /// west's route let it go.
    func testADepartureOnTheBerthAnOpposingTrainIsBoundForWaitsForIt() throws {
        var (world, east, west, berthA, berthB, w, _) = try makeBerthScene()
        try world.advance(ticks: 2)
        var coming = try XCTUnwrap(world.train(id: west))
        XCTAssertEqual(coming.execution, .travellingToStop(1, cycle: 0), "west is on its way")
        XCTAssertTrue(world.isFollowing(coming), "west holds its moving window only")
        if coming.movement.edges.last != berthA {
            XCTAssertEqual(coming.movement.edges.last, berthB)
            coming.movement.edges[coming.movement.edges.count - 1] = berthA
            world = world.replacing(coming)
        }
        try world.advance(ticks: 3)
        XCTAssertEqual(world.stationsStoppedAt(by: east), [w])
        var memo = GameWorld.DirectionMemo()
        let request = try XCTUnwrap(world.waitingRoute(of: try XCTUnwrap(world.train(id: east)), memo: &memo))
        XCTAssertTrue(request.departs)
        // Nothing west holds is in east's way: only west coming at it.
        let free = world.cover(of: world.routeStretches(of: request.candidate).stretches)
        XCTAssertFalse(world.held(try XCTUnwrap(world.train(id: west))).contains(where: free.contains), "west's window is on its own track")
        guard case .held(let holder) = world.reserving(request.candidate, following: true, memo: &memo) else {
            return XCTFail("east set off at west on the single line")
        }
        XCTAssertEqual(holder, west)
        XCTAssertEqual(WorldInvariants.violations(in: world), [])
    }

    /// The test of the step the rescue reads: an empty run passes over a
    /// berth ahead of it, not one behind it, and a service never counts.
    func testAnEmptyRunPassesOverTheBerthsAheadOfIt() {
        var run = Train(id: TrainID(rawValue: 1), name: "empty")
        run.movement.edges = [.edge(8), .edge(409), .edge(2), .edge(504)]
        run.movement.cursor = 1
        XCTAssertFalse(GameWorld.emptyRun(run, passesOver: .edge(409)), "a service is not an empty run")
        run.isDeadheading = true
        XCTAssertTrue(GameWorld.emptyRun(run, passesOver: .edge(409)))
        XCTAssertTrue(GameWorld.emptyRun(run, passesOver: .edge(504)))
        XCTAssertFalse(GameWorld.emptyRun(run, passesOver: .edge(8)), "behind it")
        XCTAssertFalse(GameWorld.emptyRun(run, passesOver: .edge(414)), "not on its way")
        XCTAssertFalse(GameWorld.emptyRun(run, passesOver: nil))
    }

    /// The test of the step ``GameWorld/berthChange(memo:)`` reads: a
    /// train whose way, past the track it is on, goes through where
    /// another stands comes behind it (the empty run out of the Taitung
    /// Depot behind the train from Hualien).
    func testATrainWhoseWayGoesThroughAnotherComesBehindIt() {
        var behind = Train(id: TrainID(rawValue: 2), name: "behind")
        behind.movement.edges = [.edge(1343), .edge(1342), .edge(524), .edge(1200)]
        let there = TrainPosition.onEdge(TrackTraversal(edge: .edge(524), direction: .backward), offset: 12_106)
        XCTAssertTrue(GameWorld.comesThrough(behind, there))
        behind.movement.cursor = 2
        XCTAssertFalse(GameWorld.comesThrough(behind, there), "on the same track, it may be ahead")
        behind.movement.cursor = 0
        XCTAssertFalse(GameWorld.comesThrough(behind, .onEdge(TrackTraversal(edge: .edge(9), direction: .forward), offset: 0)), "not on its way")
    }
}
