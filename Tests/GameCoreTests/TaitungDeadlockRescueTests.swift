@testable import GameCore
import XCTest

/// Decision 1363: the three dispatch & deadlock fixes needed for long
/// single-track real lines (Taitung Line):
/// 1. ``GameWorld/followingServiceChangingBerth(in:memo:)`` diverts a
///    following service stopped short of a station into another free berth
///    when the default berth is held by an active waiting train.
/// 2. Opposing services about to depart onto a long single-track corridor
///    (`> approachReach`) wait when an opposing service is already on the
///    way holding only its moving approach window.
/// 3. ``GameWorld/scheduledTrafficWait(of:)`` chases a waiting peer's
///    partial-route (`!departs`) blocker so meet waits hold behind live
///    following trains and still break on true cycles.
final class TaitungDeadlockRescueTests: XCTestCase {
    private let metre = WorldCoordinate.unitsPerMetre

    /// Builds a single-track station-to-station scene where `W -- e1 --`
    /// splits into main berth `e2` (where `blocker` stands facing west) and
    /// loop berth `e5` (`e4 -> e5 -> e6`), and `follower` stands on `e1`
    /// short of `node(2)` holding `e1` with a following route aimed at `e2`.
    private func makeFollowingBerthScene(loopOffset: Int64 = 2_048) throws -> (world: GameWorld, follower: TrainID, blocker: TrainID, loopBerth: TrackEdgeID) {
        var world = try SingleTrackMeet.world(scale: 1, loop: loopOffset)
        let blocker = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.backward(2), offset: 9_216)
        let follower = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(1), offset: 3_072)

        try world.setTrainTimetable(blocker, to: [
            ScheduledStop(station: SingleTrackMeet.middle, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 60)),
            ScheduledStop(station: SingleTrackMeet.west, arrival: GameTime(seconds: 300), departure: GameTime(seconds: 300)),
        ])
        try world.setTrainTimetable(follower, to: [
            ScheduledStop(station: SingleTrackMeet.west, arrival: GameTime(seconds: 0), departure: GameTime(seconds: 0)),
            ScheduledStop(station: SingleTrackMeet.middle, arrival: GameTime(seconds: 300), departure: GameTime(seconds: 300)),
        ])
        try world.setTrafficControl(true)
        try world.startTrainService(blocker)
        try world.startTrainService(follower)

        // Put `follower` on e1 short of node(2) in a partial-route following
        // state aimed at e2 (held by `blocker`), blocking `blocker`'s return to W.
        var f = try XCTUnwrap(world.train(id: follower))
        f.position = .onEdge(SingleTrackMeet.forward(1), offset: 6_000)
        f.trailEdges = []
        f.execution = .travellingToStop(1, cycle: 0)
        f.movement.edges = [.edge(2)]
        f.movement.end = 9_216
        f.movement.cursor = 0
        f.reservation = world.authorityEnvelope(of: f, to: 6_656).filter {
            if case .span(let span) = $0 { return span.edge == .edge(1) }
            return false
        }.sorted()
        world = world.replacing(f)
        return (world, follower, blocker, .edge(5))
    }

    func testFollowingServiceBlockedFromDefaultBerthTakesFreeBerthInDeadlock() throws {
        var (world, follower, blocker, loopBerth) = try makeFollowingBerthScene()
        // Advance past blocker's departure at 01:00 so both form a deadlock:
        // follower holds e1 wanting e2, blocker holds e2 wanting e1.
        try world.advance(ticks: 1)
        // Before deadlock rescue runs at tick 1 or once both wait, verify both clear.
        for _ in 0..<15 { try world.advance(ticks: 1) }

        XCTAssertEqual(world.deadlockedTrains(), [])
        XCTAssertEqual(world.stationsStoppedAt(by: blocker), [SingleTrackMeet.west])
        XCTAssertEqual(world.stationsStoppedAt(by: follower), [SingleTrackMeet.middle])
        XCTAssertEqual(world.train(id: follower)?.position.map {
            if case .onEdge(let traversal, _) = $0 { return traversal.edge }
            return .edge(0)
        }, loopBerth)
        XCTAssertEqual(WorldInvariants.violations(in: world), [])
    }

    func testFollowingServiceDoesNotDivertBeyondDetourAllowance() throws {
        let tooFarLoop = GameWorld.detourAllowance * 2
        var (world, follower, blocker, _) = try makeFollowingBerthScene(loopOffset: tooFarLoop)
        for _ in 0..<5 { try world.advance(ticks: 1) }
        XCTAssertEqual(Set(world.deadlockedTrains()), [blocker, follower])
    }

    /// Opposing branches at both ends of a 24 km single-track corridor (`e3`)
    /// so neither train stands on the other's path while their > 14 km routes
    /// share `e3` in opposite directions.
    private func makeOpposingApproachScene(doubleTrack: Bool) throws -> (world: GameWorld, east: TrainID, west: TrainID, eastDest: StationID, westDest: StationID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 2_048_000, height: 65_536),
            economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 599), speed: .normal)
        )
        let w = try world.buildTrackNode(at: WorldCoordinate(x: 160_000, y: 16_384))
        let e = try world.buildTrackNode(at: WorldCoordinate(x: 1_700_000, y: 16_384)) // 24.06 km single track
        let wa = try world.buildTrackNode(at: WorldCoordinate(x: 32_000, y: 12_288))
        let wb = try world.buildTrackNode(at: WorldCoordinate(x: 32_000, y: 20_480))
        let ea = try world.buildTrackNode(at: WorldCoordinate(x: 1_828_000, y: 12_288))
        let eb = try world.buildTrackNode(at: WorldCoordinate(x: 1_828_000, y: 20_480))
        let eWa = try world.buildTrackEdge(from: wa, to: w)
        let eWb: TrackEdgeID
        let eaEdge: TrackEdgeID
        let ebEdge: TrackEdgeID
        if doubleTrack {
            _ = try world.buildTrackEdge(from: w, to: e)
            eaEdge = try world.buildTrackEdge(from: e, to: ea)
            let w2 = try world.buildTrackNode(at: WorldCoordinate(x: 160_000, y: 24_576))
            let e2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_700_000, y: 24_576))
            eWb = try world.buildTrackEdge(from: wb, to: w2)
            _ = try world.buildTrackEdge(from: w2, to: e2)
            ebEdge = try world.buildTrackEdge(from: e2, to: eb)
        } else {
            eWb = try world.buildTrackEdge(from: wb, to: w)
            _ = try world.buildTrackEdge(from: w, to: e)
            eaEdge = try world.buildTrackEdge(from: e, to: ea)
            ebEdge = try world.buildTrackEdge(from: e, to: eb)
        }
        let sWa = try world.buildStation(named: "WA", at: PlanPoint(x: 40_000, y: 8_192)).id
        let sWb = try world.buildStation(named: "WB", at: PlanPoint(x: 40_000, y: 28_672)).id
        let sEa = try world.buildStation(named: "EA", at: PlanPoint(x: 1_820_000, y: 8_192)).id
        let sEb = try world.buildStation(named: "EB", at: PlanPoint(x: 1_820_000, y: 28_672)).id
        let lenWa = try XCTUnwrap(world.trackEdge(eWa)?.length)
        let lenWb = try XCTUnwrap(world.trackEdge(eWb)?.length)
        let lenEa = try XCTUnwrap(world.trackEdge(eaEdge)?.length)
        let lenEb = try XCTUnwrap(world.trackEdge(ebEdge)?.length)
        try world.addTrackPlatform(sWa, on: eWa, from: 2_048, to: lenWa - 2_048)
        try world.addTrackPlatform(sWb, on: eWb, from: 2_048, to: lenWb - 2_048)
        try world.addTrackPlatform(sEa, on: eaEdge, from: 2_048, to: lenEa - 2_048)
        try world.addTrackPlatform(sEb, on: ebEdge, from: 2_048, to: lenEb - 2_048)

        let lineEast = try world.createLine(named: "East", stops: [sWa, sEa]).id
        try world.setLineRuns(lineEast, to: [LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: 600 * 60, departure: 600 * 60),
            LineRunTime(arrival: 620 * 60, departure: 620 * 60),
        ])])
        let lineWest = try world.createLine(named: "West", stops: [sEb, sWb]).id
        try world.setLineRuns(lineWest, to: [LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: 602 * 60, departure: 602 * 60),
            LineRunTime(arrival: 622 * 60, departure: 622 * 60),
        ])])

        func train(_ name: String, edge: TrackEdgeID, direction: TrackEdgeDirection, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            let edgeLen = try XCTUnwrap(world.trackEdge(edge)?.length)
            let off = direction == .forward ? Int64(10_240) : edgeLen - 10_240
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: direction), offset: off))
            try world.setTrainContinuation(id, along: [], stoppingAt: off)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            return id
        }
        let east = try train("E", edge: eWa, direction: .forward, line: lineEast)
        let west = try train("W", edge: ebEdge, direction: .backward, line: lineWest)
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        return (world, east, west, sEa, sWb)
    }

    func testOpposingApproachCutOffHoldsLongSingleTrackDepartureUntilCorridorClears() throws {
        var (world, east, west, eastDest, westDest) = try makeOpposingApproachScene(doubleTrack: false)
        // East departs at 600 with moving approach window; west due at 602 must wait for east.
        try world.advance(ticks: 4)
        XCTAssertNotNil(world.train(id: east)?.execution)
        XCTAssertEqual(world.awaitedRoute(of: west)?.holder, east)
        for _ in 0..<45 { try world.advance(ticks: 1) }
        XCTAssertEqual(world.deadlockedTrains(), [])
        XCTAssertEqual(world.stationsStoppedAt(by: east), [eastDest])
        XCTAssertEqual(world.stationsStoppedAt(by: west), [westDest])
        XCTAssertEqual(WorldInvariants.violations(in: world), [])
    }

    func testOpposingApproachCutOffDoesNotHoldIndependentDoubleTrackDeparture() throws {
        var (world, east, west, _, _) = try makeOpposingApproachScene(doubleTrack: true)
        try world.advance(ticks: 4)
        XCTAssertNotNil(world.train(id: east)?.execution)
        XCTAssertNotNil(world.train(id: west)?.execution)
        XCTAssertNil(world.awaitedRoute(of: west))
        XCTAssertEqual(WorldInvariants.violations(in: world), [])
    }

    func testCurrentTrafficWaitChasesFollowerBlockerAndBreaksCycles() throws {
        var world = try SingleTrackMeet.world()
        let east = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(1), offset: 3_072)
        let ahead = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(2), offset: 9_216)
        let west = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.backward(3), offset: 3_072)

        try world.setTrainTimetable(east, to: [
            .init(station: SingleTrackMeet.west, arrival: .init(seconds: 0), departure: .init(seconds: 60)),
            .init(station: SingleTrackMeet.east, arrival: .init(seconds: 660), departure: .init(seconds: 720)),
        ])
        try world.setTrainTimetable(west, to: [
            .init(station: SingleTrackMeet.east, arrival: .init(seconds: 0), departure: .init(seconds: 120)),
            .init(station: SingleTrackMeet.middle, arrival: .init(seconds: 400), departure: .init(seconds: 460)),
            .init(station: SingleTrackMeet.west, arrival: .init(seconds: 760), departure: .init(seconds: 820)),
        ])
        try world.setTrainTimetable(ahead, to: [
            .init(station: SingleTrackMeet.middle, arrival: .init(seconds: 0), departure: .init(seconds: 900)),
            .init(station: SingleTrackMeet.east, arrival: .init(seconds: 1_200), departure: .init(seconds: 1_260)),
        ])
        try world.setTrafficControl(true)
        try world.startTrainService(east)
        try world.startTrainService(west)
        try world.startTrainService(ahead)

        // Advance `east` to middle's loop (`e5`) where it stops for the meet
        // (`6m20s` per `ScheduledTrafficTests`), then set `west` as following
        // on e3 needing `e2` held by live `ahead`.
        try world.advance(ticks: 6)
        world.setSpeed(.x1)
        try world.advance(ticks: 20)
        world.setSpeed(.normal)
        var wTrain = try XCTUnwrap(world.train(id: west))
        wTrain.position = .onEdge(SingleTrackMeet.backward(3), offset: 7_167)
        wTrain.trailEdges = []
        wTrain.execution = .travellingToStop(1, cycle: 0)
        wTrain.movement.edges = [.edge(2)]
        wTrain.movement.end = 7_168
        wTrain.movement.cursor = 0
        wTrain.movement.rate = 1_024
        wTrain.reservation = world.authorityEnvelope(of: wTrain, to: 0).filter {
            if case .span(let span) = $0 { return span.edge == .edge(3) && span.start >= 1_024 }
            return false
        }.sorted()
        var followerWorld = world.replacing(wTrain)
        XCTAssertTrue(followerWorld.isFollowing(wTrain), "west holds partial authority behind ahead")
        XCTAssertNotNil(followerWorld.scheduledTrafficWait(of: east), "live blocker keeps east's meet wait")

        // If `ahead` is stranded, meet wait clears.
        var strandedAhead = try XCTUnwrap(followerWorld.train(id: ahead))
        strandedAhead.execution = nil
        strandedAhead.timetable = []
        followerWorld = followerWorld.replacing(strandedAhead)
        XCTAssertNil(followerWorld.scheduledTrafficWait(of: east), "dead/stranded blocker breaks the wait")
    }

    /// Decision 1595: the chase above is for a single-track meet only. A
    /// slow train waiting on the loop to be overtaken (decisions 59 and
    /// 294) whose express is held short of the station behind another
    /// train stops waiting for it, as before decision 1363, rather than
    /// waiting for the train ahead of the express too.
    func testOvertakeWaitDoesNotChaseItsExpressBlocker() throws {
        var world = try ScheduledTrafficTests.overtake()
        let slow = TrainID(rawValue: 1), fast = TrainID(rawValue: 2)
        try world.advance(ticks: 5)
        let wait = try XCTUnwrap(world.scheduledTrafficWait(of: slow), "slow waits on the loop")
        XCTAssertEqual(wait.kind, .overtake)
        XCTAssertEqual(wait.other, fast)

        // Hold `fast` on e1 short of M, following into the main berth (`e2`)
        // where a live train not yet due to leave stands: move `fast` back
        // with no reservation, stand that train in the berth, then give
        // `fast` the part of its route it holds.
        var f = try XCTUnwrap(world.train(id: fast))
        f.position = .onEdge(SingleTrackMeet.forward(1), offset: 6_000)
        f.trailEdges = []
        f.execution = .travellingToStop(1, cycle: 0)
        f.movement.edges = [.edge(2)]
        f.movement.end = 9_216
        f.movement.cursor = 0
        f.reservation = []
        world = world.replacing(f)
        let ahead = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(2), offset: 9_216, cars: 1)
        try world.setTrainTimetable(ahead, to: [
            .init(station: SingleTrackMeet.middle, arrival: .init(seconds: 0), departure: .init(seconds: 3_000)),
            .init(station: SingleTrackMeet.east, arrival: .init(seconds: 3_300), departure: .init(seconds: 3_360)),
        ])
        try world.startTrainService(ahead)
        f.reservation = world.authorityEnvelope(of: f, to: 6_656).filter {
            if case .span(let span) = $0 { return span.edge == .edge(1) }
            return false
        }.sorted()
        // It has come as far as it holds: stopped short of M.
        let left = try XCTUnwrap(world.authorityLeft(of: f))
        let stopped = world.travelling(f, distance: left)
        f.position = stopped.position
        f.movement.cursor = stopped.cursor
        world = world.replacing(f)

        let express = try XCTUnwrap(world.train(id: fast))
        var memo = world.questionMemo()
        XCTAssertTrue(world.isFollowing(express), "fast holds its route only part of the way")
        let request = try XCTUnwrap(world.waitingRoute(of: express, memo: &memo))
        XCTAssertFalse(request.departs)
        let route = world.envelopeCover(of: express, memo: &memo)
        let holders = world.trackHolders(memo: &memo)
        XCTAssertEqual(world.holder(of: route, except: fast, holders: holders), ahead, "the train ahead holds fast's way on")
        let plan = world.trafficPlan(memo: &memo)
        XCTAssertNil(world.pendingTrafficWait(try XCTUnwrap(world.train(id: ahead)), plan: plan), "and waits for nobody")
        XCTAssertEqual(world.scheduledTrafficWaits().first { $0.train == slow }?.kind, .overtake)
        XCTAssertNil(world.scheduledTrafficWait(of: slow), "the overtake wait is let go, as before decision 1363")
    }
}
