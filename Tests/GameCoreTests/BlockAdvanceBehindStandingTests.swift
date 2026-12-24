@testable import GameCore
import XCTest

/// Decision 1626. A and B stand for Pingtung and Fengshan. Beyond B the
/// train on B1 goes on to C. The second loop gives B two throats even
/// when only the main track has a platform.
///
///                            /--- B2 ---\
///     A -- J ===== e2 ===== K --- B1 --- Z -- C
///           \-- return ----/
final class BlockAdvanceBehindStandingTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let a: StationID
        let b: StationID
        let leader: TrainID
        let follower: TrainID

        func departure() throws -> Train {
            let train = try XCTUnwrap(world.train(id: follower))
            return try XCTUnwrap(world.leaving(train, stop: 0, cycle: 0).train)
        }

        // Keep the departure just made by leaving(), but ask for it as
        // the line's only train. No other train represents its return plan.
        mutating func onLine(returningVia edges: [Int], listed: Bool = false) throws -> Train {
            let candidate = try departure()
            let target = candidate.timetable[1].station
            try world.stopTrainService(follower)
            let line = try world.createLine(named: "Main", stops: [a, target]).id
            try world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: [
                LineRunTime(arrival: 60, departure: 60), LineRunTime(arrival: 2_460, departure: 2_460),
            ])])
            let home = try XCTUnwrap(world.trackPlatforms(of: a).first)
            var routes = [LineRoutePreference(from: 1, to: 0, tracks: edges.map(SingleTrackMeet.backward), platform: home)]
            if listed {
                let platforms = world.trackPlatforms(of: b)
                let main = try XCTUnwrap(platforms.first { $0.edge == .edge(3) })
                let side = try XCTUnwrap(platforms.first { $0.edge == .edge(9) })
                routes.append(LineRoutePreference(from: 0, to: 1, platform: main, alternates: [side]))
            }
            try world.setLineRoutePreferences(line, to: routes)
            try world.assignTrain(follower, to: line)
            return candidate
        }
    }

    private func scene(blocks: Bool = true, single: Bool = false, short: Bool = false,
                       secondPlatform: Bool = false, turnBack: Bool = false, long: Bool = false) throws -> Scene {
        let j: Int64 = 33_792
        let k = j + (short ? 51_200 : long ? 1_344_000 : 384_000)
        let z = k + 32_768
        let extra: Int64 = long ? 576_000 : 0
        var world = try GameWorld(bounds: WorldBounds(width: 2_048_000, height: 16_384),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts),
                                  clock: GameClock(speed: .normal))
        func node(_ x: Int64, _ y: Int64 = 8_192) throws -> TrackNodeID {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        let start = try node(1_024), west = try node(j), east = try node(k), end = try node(z), beyond = try node(z + extra + 32_768)
        try world.buildTrackEdge(from: start, to: west)
        // A plain node just beyond J gives even the short leg a boundary.
        let first = short ? try node(j + 8_192) : east
        try world.buildTrackEdge(from: west, to: first)
        try world.buildTrackEdge(from: east, to: end)
        try world.buildTrackEdge(from: end, to: beyond)
        if short { try world.buildTrackEdge(from: first, to: east) }
        func loop(_ from: TrackNodeID, _ to: TrackNodeID, _ x: Int64, _ right: Int64, _ y: Int64) throws -> TrackEdgeID {
            let left = try node(x + 4_096, y), last = try node(right - 4_096, y)
            try world.buildTrackEdge(from: from, to: left, curve: .cubic(.init(x: x + 2_048, y: 8_192), .init(x: x + 2_048, y: y)))
            let side = try world.buildTrackEdge(from: left, to: last)
            try world.buildTrackEdge(from: last, to: to, curve: .cubic(.init(x: right - 2_048, y: y), .init(x: right - 2_048, y: 8_192)))
            return side
        }
        if !single { _ = try loop(west, east, j, k, 10_240) }
        let other = try loop(east, end, k, z, 6_144)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: j - 8_192, y: 12_288)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: k + 16_384, y: 12_288)).id
        let c = try world.buildStation(named: "C", at: PlanPoint(x: z + extra + 16_384, y: 12_288)).id
        try world.addTrackPlatform(a, on: .edge(1), from: 14_336, to: 30_720)
        try world.addTrackPlatform(b, on: .edge(3), from: 6_144, to: 18_432)
        if secondPlatform { try world.addTrackPlatform(b, on: other, from: 4_096, to: 16_384) }
        try world.addTrackPlatform(c, on: .edge(4), from: extra + 6_144, to: extra + 18_432)
        if long { try world.closeTrack(other) } // No bypass of B on the way to C.

        let leader = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(3), offset: 18_432)
        let follower = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(1), offset: 30_720, cars: short ? 10 : 2)
        try world.setTrainTimetable(leader, to: [
            ScheduledStop(station: b, arrival: .init(minutes: 0), departure: .init(minutes: 12), reverses: turnBack),
            ScheduledStop(station: turnBack ? a : c, arrival: .init(minutes: 20), departure: .init(minutes: 20)),
        ])
        try world.setTrainTimetable(follower, to: [
            ScheduledStop(station: a, arrival: .init(minutes: 0), departure: .init(minutes: 1)),
            ScheduledStop(station: long ? c : b, arrival: .init(minutes: 8), departure: .init(minutes: 8)),
        ])
        try world.setTrafficControl(true)
        world.setBlockSections(blocks)
        try world.startTrainService(leader)
        try world.startTrainService(follower)
        return Scene(world: world, a: a, b: b, leader: leader, follower: follower)
    }

    func testWaitsAtLastClearBlockThenEntersWhenTheLeaderLeaves() throws {
        let s = try scene()
        let candidate = try s.departure()
        guard case .held = s.world.reserving(candidate, following: true) else { return XCTFail("ordinary request must wait") }
        guard case .granted(let granted) = s.world.reservingDeparture(candidate) else { return XCTFail("no advance from A") }
        // 2,048 to J, then three blocks. K at 384,000 is a junction,
        // and B1 is less than the following gap beyond K.
        XCTAssertEqual(granted.reservation, s.world.authorityEnvelope(of: candidate, to: 2_048 + 288_000).sorted())

        var seconds = s.world
        seconds.setSpeed(.x10)
        for _ in 0..<600 { try seconds.advance(ticks: 1) }
        let waiting = try XCTUnwrap(seconds.train(id: s.follower))
        XCTAssertEqual(seconds.train(id: s.leader)?.execution, .waitingAtStop(0, cycle: 0))
        XCTAssertEqual(waiting.execution, .travellingToStop(1, cycle: 0))
        XCTAssertEqual(waiting.times?.departure, GameTime(minutes: 1))
        // The reservation includes the span containing 288,000. Its last
        // usable point precedes the first unreserved span at 288,768.
        XCTAssertEqual(waiting.position, .onEdge(SingleTrackMeet.forward(2), offset: 288_767))
        XCTAssertEqual(seconds.authorityLeft(of: waiting), 0)
        XCTAssertTrue(seconds.foulingNodes(covering: seconds.bodyStretches(of: waiting)).isEmpty)
        XCTAssertEqual(WorldInvariants.violations(in: seconds), [])
        var batch = s.world
        try batch.advance(ticks: 10)
        seconds.setSpeed(.normal)
        XCTAssertEqual(batch, seconds)

        seconds.setSpeed(.x10)
        for _ in 600..<1_500 { try seconds.advance(ticks: 1) }
        XCTAssertEqual(seconds.stationsStoppedAt(by: s.follower), [s.b])
        XCTAssertEqual(seconds.deadlockedTrains(), [])
        XCTAssertEqual(WorldInvariants.violations(in: seconds), [])
        seconds.setSpeed(.normal)
        batch = s.world
        try batch.advance(ticks: 25)
        XCTAssertEqual(batch, seconds)
    }

    private func assertHeld(_ s: Scene, file: StaticString = #filePath, line: UInt = #line) throws {
        guard case .held = s.world.reservingDeparture(try s.departure()) else {
            return XCTFail("unsafe departure", file: file, line: line)
        }
        var world = s.world
        try world.advance(ticks: 3)
        XCTAssertEqual(world.stationsStoppedAt(by: s.follower), [s.a], file: file, line: line)
        XCTAssertEqual(world.train(id: s.follower)?.execution, .waitingAtStop(0, cycle: 0), file: file, line: line)
        XCTAssertEqual(WorldInvariants.violations(in: world), [], file: file, line: line)
    }

    func testSingleTrackTurnbackKeepsFollowerAtA() throws {
        try assertHeld(scene(single: true, turnBack: true))
    }

    func testTurnbackUsingTheOutboundTrackDespiteASecondTrackHolds() throws {
        try assertHeld(scene(turnBack: true))
    }

    func testSingleTrackWithoutAReturnServiceStillHolds() throws {
        try assertHeld(scene(single: true))
    }

    func testOnlyTheCandidatesOwnReturnPlanUsesTheSameTrackAgainstIt() throws {
        var s = try scene()
        var separate = s
        let outbound = try separate.onLine(returningVia: [3, 7, 6, 5, 1])
        guard case .granted = separate.world.reservingDeparture(outbound) else { return XCTFail("separate return track") }
        let shared = try s.onLine(returningVia: [3, 2, 1])
        guard case .held = s.world.reservingDeparture(shared) else { return XCTFail("e2 is bidirectional") }
    }

    func testIdleTrainOnTheOnlyPlatformKeepsFollowerAtA() throws {
        var s = try scene()
        // Even with a timetable and a positive rate, it has no departure.
        try s.world.stopTrainService(s.leader)
        try assertHeld(s)
    }

    func testFinalDwellKeepsFollowerAtAWhileTheServiceIsStillActive() throws {
        var s = try scene()
        let last = try XCTUnwrap(s.world.train(id: s.leader)?.timetable.first)
        try s.world.stopTrainService(s.leader)
        try s.world.setTrainTimetable(s.leader, to: [last])
        try s.world.startTrainService(s.leader)
        XCTAssertEqual(s.world.train(id: s.leader)?.execution, .waitingAtStop(0))
        try assertHeld(s)
    }

    func testManuallyHeldServiceWithAnOnwardCallKeepsFollowerAtA() throws {
        var s = try scene()
        try s.world.setTrainMovementRate(s.leader, to: 0)
        try assertHeld(s)
    }

    func testStandingServiceMustFaceOurWay() throws {
        var s = try scene()
        let candidate = try s.onLine(returningVia: [3, 7, 6, 5, 1])
        try s.world.stopTrainService(s.leader)
        try s.world.reverseTrain(s.leader)
        try s.world.setTrainContinuation(s.leader, along: [], stoppingAt: 15_360)
        try s.world.startTrainService(s.leader)
        XCTAssertEqual(s.world.stationsStoppedAt(by: s.leader), [s.b])
        guard case .held = s.world.reservingDeparture(candidate) else { return XCTFail("facing the follower") }
    }

    func testAnotherTrainStoppedBetweenStationsPreventsAdvancing() throws {
        var s = try scene()
        let candidate = try s.onLine(returningVia: [3, 7, 6, 5, 1])
        let stalled = try SingleTrackMeet.stand(&s.world, edge: SingleTrackMeet.forward(2), offset: 350_000)
        try s.world.setTrainMovementRate(stalled, to: 0)
        XCTAssertTrue(s.world.stationsStoppedAt(by: stalled).isEmpty)
        guard case .held = s.world.reservingDeparture(candidate) else { return XCTFail("stopped between stations") }
    }

    func testHeadFitsButTailWouldStillBeInTheDepartureThroat() throws {
        let s = try scene(short: true)
        let train = try s.departure()
        let route = s.world.authorityEnvelopes(of: train)
        XCTAssertEqual(s.world.blockBoundary(route, atOrBefore: route.length - GameWorld.followingGap), 2_048 + 8_192)
        XCTAssertGreaterThan(train.length, 8_192)
        try assertHeld(s)
    }

    func testAlternativePlatformWinsBeforePartialAuthority() throws {
        let s = try scene(secondPlatform: true)
        let candidate = try s.departure()
        XCTAssertEqual(candidate.movement.remainingEdges.last, .edge(3))
        guard case .granted(let granted) = s.world.reservingDeparture(candidate) else { return XCTFail("B2 is free") }
        XCTAssertEqual(granted.movement.remainingEdges.last, .edge(9))
        XCTAssertNil(s.world.authorityLeft(of: granted))
        var world = s.world
        try world.advance(ticks: 10)
        XCTAssertEqual(world.train(id: s.follower)?.position, .onEdge(SingleTrackMeet.forward(9), offset: 16_384))
        XCTAssertEqual(world.stationsStoppedAt(by: s.leader), [s.b])
        XCTAssertEqual(WorldInvariants.violations(in: world), [])
    }

    func testWithoutBlocksTheSameDepartureStillWaits() throws {
        try assertHeld(scene(blocks: false))
    }

    func testTheSecondListedPlatformWinsBeforeQueuingForTheFirst() throws {
        var s = try scene(secondPlatform: true)
        let candidate = try s.onLine(returningVia: [3, 7, 6, 5, 1], listed: true)
        var memo = GameWorld.PathMemo()
        let listed = try XCTUnwrap(s.world.listedDepartures(of: candidate, memo: &memo))
        XCTAssertEqual(listed.count, 2)
        // A real run may reserve only to its home signal even with B2 free.
        let second = try XCTUnwrap(listed.last)
        guard case .granted(let direct) = s.world.reserving(second, following: true) else { return XCTFail("B2 is free") }
        guard case .granted(let granted) = s.world.reservingDeparture(candidate) else { return XCTFail("B2 is listed") }
        XCTAssertEqual(granted.movement.remainingEdges.last, .edge(9))
        XCTAssertEqual(granted.reservation, direct.reservation)
    }

    func testLongLegKeepsTheMovingApproachLimitBehindAnIntermediateStop() throws {
        var s = try scene(long: true)
        let candidate = try s.onLine(returningVia: [4, 3, 7, 6, 5, 1])
        let envelopes = s.world.authorityEnvelopes(of: candidate)
        var paths = GameWorld.PathMemo()
        let limit = try XCTUnwrap(s.world.approachLimit(of: candidate, envelopes, memo: &paths))
        XCTAssertEqual(limit, 2_048 + 9 * GameWorld.blockLength)
        XCTAssertGreaterThan(try XCTUnwrap(s.world.approachEnd(of: candidate, envelopes)), 1_344_000 + 18_432 + 2_048)
        guard case .held = s.world.reserving(candidate, following: true) else { return XCTFail("B blocks the approach") }
        guard case .granted(let granted) = s.world.reservingDeparture(candidate) else { return XCTFail("safe advance") }
        XCTAssertEqual(granted.reservation, s.world.authorityEnvelope(envelopes, to: limit).sorted())
    }
}
