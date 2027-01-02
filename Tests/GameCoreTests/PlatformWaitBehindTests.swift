import Foundation
@testable import GameCore
import XCTest

/// Decision 559: with traffic control off, a train of real runs does not
/// wait for a platform (decision 228) that another train is due on when
/// that train can only come to it past this one: its way ahead runs over
/// the track this one stands on. The Taoyuan Airport MRT bought under the
/// simple rules (decision 556) stopped this way at Chang Gung Memorial
/// Hospital before six in the morning: the train starting its run there
/// for Taipei at 05:56 waited for its platform at the National Taiwan
/// Sport University, which an empty run out of the Luzhu depot was due on,
/// and that empty run stood behind it on the same track all day.
///
///   P1 (T) ──┐
///            j ──────── H ──────────── E ──
///   P2 (T) ──┘
///
/// S stands at H for its run to T at 06:00, due there at 06:06. D runs E to
/// T at 05:50, not calling at H, due at T at 06:05 and out of it again at
/// 06:10, and is bound for P1, as P2 is taken: W stands there for its run
/// at 06:40. When S is due to leave, P1 is D's until 06:13, within
/// fifteen minutes (``GameWorld/platformHold``), but D is behind S on the
/// single track and cannot come to P1 before S has gone.
final class PlatformWaitBehindTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let s: TrainID
        let d: TrainID
        let t: StationID
        let h: StationID
    }

    private func run(_ from: Int, _ to: Int, at minute: Int64, taking minutes: Int64) -> LineRun {
        LineRun(from: from, to: to, times: [
            LineRunTime(arrival: minute * 60, departure: minute * 60), LineRunTime(arrival: (minute + minutes) * 60, departure: (minute + minutes) * 60),
        ])
    }

    private func makeScene(trafficControl: Bool = false) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 200_704, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 5 * 60 + 49), speed: .normal)
        )
        // Every turnout within 1 in 16 of straight on (see `TrackNodeEnd`).
        let p1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 9_216))
        let p2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 20_480, y: 8_192))
        let x = try world.buildTrackNode(at: WorldCoordinate(x: 102_400, y: 8_192))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 198_656, y: 8_192))
        try world.buildTrackEdge(from: p1, to: j)   // e1, P1
        try world.buildTrackEdge(from: p2, to: j)   // e2, P2
        try world.buildTrackEdge(from: j, to: x)    // e3, H
        try world.buildTrackEdge(from: x, to: east) // e4, E
        let t = try world.buildStation(named: "T", at: PlanPoint(x: 6_144, y: 12_288)).id
        let h = try world.buildStation(named: "H", at: PlanPoint(x: 71_680, y: 12_288)).id
        let e = try world.buildStation(named: "E", at: PlanPoint(x: 153_600, y: 12_288)).id
        for (station, edge, from, to) in [(t, 1, 2_048, 14_336), (t, 2, 2_048, 14_336), (h, 3, 40_960, 61_440), (e, 4, 40_960, 61_440)] {
            try world.addTrackPlatform(station, on: .edge(edge), from: Int64(from), to: Int64(to))
        }
        try world.setTrafficControl(trafficControl)
        let performance = TrainPerformance(acceleration: 125, braking: 100, topSpeed: 8)
        let local = try world.createLine(named: "Local", stops: [h, t]).id
        try world.setLineRuns(local, to: [run(0, 1, at: 360, taking: 6)])
        let express = try world.createLine(named: "Express", stops: [e, t]).id
        try world.setLineRuns(express, to: [run(0, 1, at: 350, taking: 15), run(1, 0, at: 370, taking: 15)])
        let branch = try world.createLine(named: "Branch", stops: [t, h]).id
        try world.setLineRuns(branch, to: [run(0, 1, at: 400, taking: 6)])
        var ids: [TrainID] = []
        // S at H and D at E facing west, W on P2 facing east.
        for (name, traversal, at, line) in [
            ("S", TrackTraversal(edge: .edge(3), direction: .backward), Int64(40_960), local),
            ("D", TrackTraversal(edge: .edge(4), direction: .backward), Int64(55_296), express),
            ("W", TrackTraversal(edge: .edge(2), direction: .forward), Int64(14_336), branch),
        ] {
            try world.setLinePerformance(line, to: performance)
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(traversal, offset: at))
            try world.setTrainContinuation(id, along: [], stoppingAt: at)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            ids.append(id)
        }
        return Scene(world: world, s: ids[0], d: ids[1], t: t, h: h)
    }

    /// D sets off for P1, the free one, and comes up behind S at H.
    func testTheEmptyPlatformIsBookedByTheTrainBehind() throws {
        var scene = try makeScene()
        try scene.world.advance(ticks: 2)
        let d = try XCTUnwrap(scene.world.train(id: scene.d))
        guard case .travellingToStop? = d.execution else { return XCTFail("D is on its way: \(String(describing: d.execution))") }
        XCTAssertEqual(d.movement.edges.last, .edge(1), "bound for P1")
        XCTAssertTrue(d.movement.remainingEdges.contains(.edge(3)), "past H, where S stands")
    }

    /// S leaves at 06:00 and is at T by 06:09; D has followed it past H.
    /// Before, S waited at H for P1 to come free of D, and D, behind it,
    /// never came.
    func testTheTrainAheadLeavesAndTheOneBehindFollows() throws {
        var scene = try makeScene()
        for _ in 0..<20 { try scene.world.advance(ticks: 1) }
        XCTAssertEqual(scene.world.stationsStoppedAt(by: scene.s), [scene.t], "S has come to T")
        let d = try XCTUnwrap(scene.world.train(id: scene.d))
        guard case .onEdge(let traversal, let offset)? = d.position else { return XCTFail("D is on the track") }
        XCTAssertTrue(traversal.edge == .edge(1) || (traversal.edge == .edge(3) && offset > 40_960), "D is past H: \(traversal) @\(offset)")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// The trains change their way at the services' phase, so a minute in
    /// one step leaves them where sixty one-second steps do (decision 37).
    func testAMinuteInOneStepIsSixtyOneSecondSteps() throws {
        var whole = try makeScene().world
        var seconds = whole
        seconds.setSpeed(.x10)
        for minute in 1...40 {
            try whole.advance(ticks: 1)
            try seconds.advance(ticks: 60)
            XCTAssertEqual(whole.trains, seconds.trains, "minute \(minute)")
            if whole.trains != seconds.trains { break }
        }
    }

    /// Decision 2576: with traffic control off, a high-speed train continuing
    /// through an intermediate station keeps off a platform on the opposing
    /// track even when throat crossovers on both sides of the station let it
    /// rejoin its own track within `platformApproach`; on a conventional line
    /// it falls back to that free opposing platform only when every
    /// same-direction platform is taken (as on the Taoyuan Airport MRT in
    /// `DepotLadderSpacingTests`).
    func testThroughTrainDoesNotCrossOntoOpposingPlatform() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 163_840, height: 16_384),
            economy: fixtureEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 6 * 60), speed: .normal)
        )
        // Single-track ends at West and East joining a double-track main line
        // through Mid (north = eastbound, south = westbound under keep-left).
        let w0 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 5_120))
        let w1 = try world.buildTrackNode(at: WorldCoordinate(x: 15_360, y: 5_120))
        let xs: [Int64] = [19_456, 49_152, 59_392, 75_776, 86_016, 129_024]
        let north = try xs.map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: 4_096)) }
        let south = try xs.map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: 6_144)) }
        let e0 = try world.buildTrackNode(at: WorldCoordinate(x: 133_120, y: 5_120))
        let e1 = try world.buildTrackNode(at: WorldCoordinate(x: 147_456, y: 5_120))

        let eWest = try world.buildTrackEdge(from: w0, to: w1)
        let eWN = try world.buildTrackEdge(from: w1, to: north[0], curve: .cubic(PlanPoint(x: 17_408, y: 5_120), PlanPoint(x: 17_408, y: 4_096)))
        let eWS = try world.buildTrackEdge(from: w1, to: south[0], curve: .cubic(PlanPoint(x: 17_408, y: 5_120), PlanPoint(x: 17_408, y: 6_144)))
        var eNorth: [TrackEdgeID] = []
        var eSouth: [TrackEdgeID] = []
        for i in 0..<(xs.count - 1) {
            eNorth.append(try world.buildTrackEdge(from: north[i], to: north[i + 1]))
            eSouth.append(try world.buildTrackEdge(from: south[i], to: south[i + 1]))
        }
        let eNE = try world.buildTrackEdge(from: north.last!, to: e0, curve: .cubic(PlanPoint(x: 131_072, y: 4_096), PlanPoint(x: 131_072, y: 5_120)))
        let eSE = try world.buildTrackEdge(from: south.last!, to: e0, curve: .cubic(PlanPoint(x: 131_072, y: 6_144), PlanPoint(x: 131_072, y: 5_120)))
        let eEast = try world.buildTrackEdge(from: e0, to: e1)
        // Throat crossovers west of Mid (north[1] -> south[2], within platformApproach)
        // and east of Mid (south[3] -> north[4]) so a train could rejoin north track.
        _ = try world.buildTrackEdge(
            from: north[1], to: south[2],
            curve: .cubic(PlanPoint(x: 54_272, y: 4_096), PlanPoint(x: 54_272, y: 6_144))
        )
        _ = try world.buildTrackEdge(
            from: south[3], to: north[4],
            curve: .cubic(PlanPoint(x: 80_896, y: 6_144), PlanPoint(x: 80_896, y: 4_096))
        )

        let west = try world.buildStation(named: "West", at: PlanPoint(x: 8_192, y: 8_192)).id
        let mid = try world.buildStation(named: "Mid", at: PlanPoint(x: 67_584, y: 8_192)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 140_288, y: 8_192)).id
        for (station, edge, from, to): (StationID, TrackEdgeID, Int64, Int64) in [
            (west, eWest, 2_048, 12_288),
            (mid, eNorth[2], 2_048, 14_336), (mid, eSouth[2], 2_048, 14_336),
            (east, eEast, 2_048, 12_288),
        ] {
            try world.addTrackPlatform(station, on: edge, from: from, to: to)
        }
        world.setKeepLeft(true)
        try world.setTrafficControl(false)

        let line = try world.createLine(named: "Main", stops: [west, mid, east]).id
        let times = [
            LineRunTime(arrival: 360 * 60, departure: 360 * 60),
            LineRunTime(arrival: 365 * 60, departure: 366 * 60),
            LineRunTime(arrival: 372 * 60, departure: 372 * 60),
        ]
        try world.setLineRuns(line, to: [
            LineRun(from: 0, to: 2, times: times),
            LineRun(from: 2, to: 0, times: times),
        ])
        let midNorth = try XCTUnwrap(world.trackPlatforms(of: mid).first { $0.edge == eNorth[2] })
        let midSouth = try XCTUnwrap(world.trackPlatforms(of: mid).first { $0.edge == eSouth[2] })
        let eastPlat = try XCTUnwrap(world.trackPlatforms(of: east).first)
        let westPlat = try XCTUnwrap(world.trackPlatforms(of: west).first)
        try world.setLineRoutePreferences(line, to: [
            LineRoutePreference(from: 0, to: 1, tracks: ([eWest, eWN] + eNorth[0...2]).map { TrackTraversal(edge: $0, direction: .forward) }, platform: midNorth),
            LineRoutePreference(from: 1, to: 2, tracks: (eNorth[2...4] + [eNE, eEast]).map { TrackTraversal(edge: $0, direction: .forward) }, platform: eastPlat),
            LineRoutePreference(from: 2, to: 1, tracks: ([eEast, eSE] + eSouth[2...4].reversed()).map { TrackTraversal(edge: $0, direction: .backward) }, platform: midSouth),
            LineRoutePreference(from: 1, to: 0, tracks: (eSouth[0...2].reversed() + [eWS, eWest]).map { TrackTraversal(edge: $0, direction: .backward) }, platform: westPlat),
        ])

        // Blocker stands on Mid's eastbound platform (eNorth[2]) for 20 minutes.
        let blocker = try world.purchaseTrain(named: "Blocker").id
        try world.setTrainCars(blocker, to: 2)
        try world.placeTrain(blocker, at: .onEdge(TrackTraversal(edge: eNorth[2], direction: .forward), offset: 14_336))
        try world.setTrainContinuation(blocker, along: [], stoppingAt: 14_336)
        try world.assignTrain(blocker, to: line)
        world.trains[0].timetable = [
            ScheduledStop(station: mid, arrival: GameTime(minutes: 360), departure: GameTime(minutes: 380)),
            ScheduledStop(station: east, arrival: GameTime(minutes: 386), departure: GameTime(minutes: 386)),
        ]
        world.trains[0].execution = .waitingAtStop(0, cycle: 0)

        // Runner departs West heading West -> Mid -> East (not reversing at Mid).
        let runner = try world.purchaseTrain(named: "Runner").id
        try world.setTrainCars(runner, to: 2)
        let start = TrainPosition.onEdge(TrackTraversal(edge: eWest, direction: .forward), offset: 12_288)
        try world.placeTrain(runner, at: start)
        try world.setTrainContinuation(runner, along: [], stoppingAt: 12_288)
        try world.assignTrain(runner, to: line)
        world.trains[1].timetable = [
            ScheduledStop(station: west, arrival: GameTime(minutes: 360), departure: GameTime(minutes: 360)),
            ScheduledStop(station: mid, arrival: GameTime(minutes: 365), departure: GameTime(minutes: 366)),
            ScheduledStop(station: east, arrival: GameTime(minutes: 372), departure: GameTime(minutes: 372)),
        ]
        world.trains[1].execution = .waitingAtStop(0, cycle: 0)

        let train = try XCTUnwrap(world.train(id: runner))
        let lineValue = try XCTUnwrap(world.lines.first)
        XCTAssertTrue(
            world.oneWayAgainst(lineValue, length: train.length).contains(TrackTraversal(edge: eSouth[2], direction: .forward)),
            "Mid's south platform is westbound-only"
        )
        let plain = try XCTUnwrap(world.path(from: start, toStation: mid, length: train.length))
        XCTAssertEqual(plain.traversals.last?.edge, eNorth[2])
        // Conventional line: every same-direction platform is taken, so it may
        // still borrow the free opposing platform as a last resort.
        var conventionalMemo = GameWorld.PathMemo()
        let conventionalDiverted = world.freePlatformPath(plain, from: start, toStation: mid, for: train, next: (stop: 1, cycle: 0), memo: &conventionalMemo)
        XCTAssertEqual(conventionalDiverted?.traversals.last?.edge, eSouth[2])
        // High-speed line (such as THSR past Wuri Depot's throat crossover):
        // never crosses onto the opposing track at an intermediate station.
        try world.setLinePerformance(line, to: .highSpeed)
        var memo = GameWorld.PathMemo()
        let diverted = world.freePlatformPath(plain, from: start, toStation: mid, for: train, next: (stop: 1, cycle: 0), memo: &memo)
        XCTAssertNil(diverted, "must not divert a high-speed eastbound through-train onto the westbound platform eSouth[2]")
    }
}
