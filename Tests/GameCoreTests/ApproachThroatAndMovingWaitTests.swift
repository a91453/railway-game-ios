import Foundation
@testable import GameCore
import XCTest

/// Decision 1363 regression guards for high-speed double-track termini and
/// scheduled meets:
/// 1. `opposingApproachCutOff` must not hold a departing train on a double-track
///    line just because it shares a short terminal/crossover throat
///    (`<= approachReach`) in reverse with an approaching long-leg train.
/// 2. `currentTrafficWait` must keep its wait while the awaited train is still
///    moving along its leg, even if the waiting train occupies its default
///    berth ahead.
final class ApproachThroatAndMovingWaitTests: XCTestCase {
    private func at(_ minute: Int64) -> LineRunTime {
        LineRunTime(arrival: minute * 60, departure: minute * 60)
    }

    private func sCurve(from a: WorldCoordinate, to b: WorldCoordinate) -> TrackCurve {
        let midX = (a.x + b.x) / 2
        return .cubic(PlanPoint(x: midX, y: a.y), PlanPoint(x: midX, y: b.y))
    }

    /// Double-track 30 km mainline joining a short ~400 m single-track terminus
    /// throat before a two-platform terminus Z:
    ///
    ///             ┌── upper (30 km) ──┐
    ///   P ──p0── J1                   J2 ──throat (400 m)── J3 ──z1 (Z)
    ///             └── lower (30 km) ──┘                      └──z2 (Z)
    ///
    /// A departs P → Z on `upper` + `throat` + `z1` (long leg > 14 km); while A
    /// is still far away on `upper`, B departs Z (`z2`) → P across `throat` in
    /// the reverse direction onto `lower`. Because the shared opposing throat
    /// is far shorter than `approachReach`, B departs immediately instead of
    /// waiting 30 km for A.
    func testOpposingApproachCutOffAllowsDepartureOverShortSharedTerminalThroat() throws {
        var (world, a, b, pStation, zStation) = try makeThroatScene()
        // Advance to 10:01: A has departed P on its >30 km leg (> approachReach).
        try world.advance(ticks: 6)
        let trainA = try XCTUnwrap(world.train(id: a))
        guard case .travellingToStop? = trainA.execution else {
            return XCTFail("expected A to be travelling at 10:01, got \(String(describing: trainA.execution))")
        }
        XCTAssertGreaterThan(world.routeLength(of: trainA), GameWorld.approachReach)

        // Advance past B's 10:02 departure (to 10:04): B must depart Z across
        // the short shared throat while A is still > 20 km away on `upper`.
        try world.advance(ticks: 3)
        let trainB = try XCTUnwrap(world.train(id: b))
        guard case .travellingToStop? = trainB.execution else {
            return XCTFail("expected B to depart across short shared throat while A is far away, got \(String(describing: trainB.execution))")
        }
        XCTAssertTrue(world.deadlockedTrains().isEmpty)

        // Run through arrival of both trains with zero deadlocks.
        for _ in 0..<25 {
            try world.advance(ticks: 1)
            XCTAssertTrue(world.deadlockedTrains().isEmpty)
        }
        XCTAssertEqual(world.stationsStoppedAt(by: a), [zStation])
        XCTAssertEqual(world.stationsStoppedAt(by: b), [pStation])
    }

    /// Decision 2565: the same line with 10 km of single track before Z,
    /// less than `approachReach` and less than half the line. B waits at Z
    /// until A is in, rather than setting off at it: the two would stand
    /// face to face on the single track, as on the Taitung Line.
    func testADepartureWaitsForATrainComingOverTheSingleTrackOfADoubleLine() throws {
        var (world, a, b, pStation, zStation) = try makeThroatScene(throat: 640_000, leavingZ: 612)
        try world.advance(ticks: 19)
        guard case .travellingToStop? = world.train(id: a)?.execution else { return XCTFail("A is on its way at 10:14") }
        XCTAssertEqual(world.stationsStoppedAt(by: b), [zStation], "B waits for A")
        for _ in 0..<70 {
            try world.advance(ticks: 1)
            XCTAssertTrue(world.deadlockedTrains().isEmpty)
        }
        XCTAssertEqual(world.stationsStoppedAt(by: a), [zStation])
        XCTAssertEqual(world.stationsStoppedAt(by: b), [pStation])
    }

    /// The line above, with `throat` units of single track, B leaving Z at
    /// `leavingZ` minutes.
    private func makeThroatScene(throat: Int64 = 25_600, leavingZ: Int64 = 602) throws -> (world: GameWorld, a: TrainID, b: TrainID, p: StationID, z: StationID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 2_400_000 + throat, height: 65_536),
            economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        let pPos = WorldCoordinate(x: 1_024, y: 32_768)
        let j1Pos = WorldCoordinate(x: 32_768, y: 32_768)
        let u1Pos = WorldCoordinate(x: 96_768, y: 24_576)
        let u2Pos = WorldCoordinate(x: 1_984_768, y: 24_576)
        let l1Pos = WorldCoordinate(x: 96_768, y: 40_960)
        let l2Pos = WorldCoordinate(x: 1_984_768, y: 40_960)
        let j2Pos = WorldCoordinate(x: 2_048_768, y: 32_768)
        let j3Pos = WorldCoordinate(x: 2_048_768 + throat, y: 32_768)
        let z1StartPos = WorldCoordinate(x: 2_112_768 + throat, y: 24_576)
        let z1EndPos = WorldCoordinate(x: 2_154_400 + throat, y: 24_576)
        let z2StartPos = WorldCoordinate(x: 2_112_768 + throat, y: 40_960)
        let z2EndPos = WorldCoordinate(x: 2_154_400 + throat, y: 40_960)

        let p = try world.buildTrackNode(at: pPos)
        let j1 = try world.buildTrackNode(at: j1Pos)
        let u1 = try world.buildTrackNode(at: u1Pos)
        let u2 = try world.buildTrackNode(at: u2Pos)
        let l1 = try world.buildTrackNode(at: l1Pos)
        let l2 = try world.buildTrackNode(at: l2Pos)
        let j2 = try world.buildTrackNode(at: j2Pos)
        let j3 = try world.buildTrackNode(at: j3Pos)
        let z1Start = try world.buildTrackNode(at: z1StartPos)
        let z1End = try world.buildTrackNode(at: z1EndPos)
        let z2Start = try world.buildTrackNode(at: z2StartPos)
        let z2End = try world.buildTrackNode(at: z2EndPos)

        let eP = try world.buildTrackEdge(from: p, to: j1)
        _ = try world.buildTrackEdge(from: j1, to: u1, curve: sCurve(from: j1Pos, to: u1Pos))
        _ = try world.buildTrackEdge(from: u1, to: u2)
        _ = try world.buildTrackEdge(from: u2, to: j2, curve: sCurve(from: u2Pos, to: j2Pos))
        _ = try world.buildTrackEdge(from: j1, to: l1, curve: sCurve(from: j1Pos, to: l1Pos))
        _ = try world.buildTrackEdge(from: l1, to: l2)
        _ = try world.buildTrackEdge(from: l2, to: j2, curve: sCurve(from: l2Pos, to: j2Pos))
        let eThroat = try world.buildTrackEdge(from: j2, to: j3)
        _ = try world.buildTrackEdge(from: j3, to: z1Start, curve: sCurve(from: j3Pos, to: z1StartPos))
        let eZ1 = try world.buildTrackEdge(from: z1Start, to: z1End)
        _ = try world.buildTrackEdge(from: j3, to: z2Start, curve: sCurve(from: j3Pos, to: z2StartPos))
        let eZ2 = try world.buildTrackEdge(from: z2Start, to: z2End)

        let throatLen = try XCTUnwrap(world.trackEdge(eThroat)?.length)
        XCTAssertLessThan(throatLen, GameWorld.approachReach)

        let pStation = try world.buildStation(named: "P", at: PlanPoint(x: 16_000, y: 32_768)).id
        let zStation = try world.buildStation(named: "Z", at: PlanPoint(x: 2_134_400 + throat, y: 32_768)).id
        try world.addTrackPlatform(pStation, on: eP, from: 4_096, to: 20_480)
        try world.addTrackPlatform(zStation, on: eZ1, from: 8_192, to: 32_000)
        try world.addTrackPlatform(zStation, on: eZ2, from: 8_192, to: 32_000)

        let lineA = try world.createLine(named: "A", stops: [pStation, zStation]).id
        try world.setLineRuns(lineA, to: [LineRun(from: 0, to: 1, times: [at(600), at(620)])])
        let lineB = try world.createLine(named: "B", stops: [zStation, pStation]).id
        try world.setLineRuns(lineB, to: [LineRun(from: 0, to: 1, times: [at(leavingZ), at(leavingZ + 20)])])

        let a = try world.purchaseTrain(named: "A").id
        try world.setTrainCars(a, to: 2)
        try world.placeTrain(a, at: .onEdge(TrackTraversal(edge: eP, direction: .forward), offset: 20_480))
        try world.setTrainContinuation(a, along: [], stoppingAt: 20_480)
        try world.setTrainMovementRate(a, to: 4_096)
        try world.assignTrain(a, to: lineA)

        let z2Len = try XCTUnwrap(world.trackEdge(eZ2)?.length)
        let bOff = z2Len - 8_192
        let b = try world.purchaseTrain(named: "B").id
        try world.setTrainCars(b, to: 2)
        try world.placeTrain(b, at: .onEdge(TrackTraversal(edge: eZ2, direction: .backward), offset: bOff))
        try world.setTrainContinuation(b, along: [], stoppingAt: bOff)
        try world.setTrainMovementRate(b, to: 4_096)
        try world.assignTrain(b, to: lineB)

        try world.setTrafficControl(true)
        world.setBlockSections(true)

        return (world, a, b, pStation, zStation)
    }

    /// A waiting train at M that holds a scheduled traffic wait for an
    /// approaching train still moving freely on its leg (with a partial
    /// moving-approach reservation) must NOT cancel its wait even when the
    /// waiting train stands on the approaching train's default platform ahead.
    func testCurrentTrafficWaitDoesNotBreakWhileApproachingTrainIsStillMoving() throws {
        // Scale 120 makes W → M > 20 km (> approachReach = 14 km), so East
        // departs W with a moving approach window while Slow stands on M's
        // straight platform > 20 km ahead (exact Kyushu Shinkansen shape).
        let scale: Int64 = 120
        var world = try SingleTrackMeet.world(scale: scale)

        let lineEast = try world.createLine(named: "East", stops: [SingleTrackMeet.west, SingleTrackMeet.middle, SingleTrackMeet.east]).id
        try world.setLineRuns(lineEast, to: [
            LineRun(from: 0, to: 2, times: [
                LineRunTime(arrival: 60, departure: 60),
                LineRunTime(arrival: 720, departure: 780),
                LineRunTime(arrival: 1_440, departure: 1_440),
            ]),
        ])
        let east = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(1), offset: 3_072 * scale)
        try world.setTrainMovementRate(east, to: 4_096)
        try world.assignTrain(east, to: lineEast)

        // Occupy M's loop (edge 5) so East routes to M's straight platform
        // (edge 2) where Slow stands waiting to depart M → E.
        _ = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(5), offset: 4_000 * scale)

        let slowOff: Int64 = 9_216 * scale
        let slow = try SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(2), offset: slowOff)
        try world.setTrainMovementRate(slow, to: 1_536)
        try world.setTrainTimetable(slow, to: [
            ScheduledStop(station: SingleTrackMeet.middle, arrival: .zero, departure: .init(seconds: 180)),
            ScheduledStop(station: SingleTrackMeet.east, arrival: .init(seconds: 900), departure: .init(seconds: 960)),
        ])
        try world.startTrainService(slow)

        try world.setTrafficControl(true)
        world.setBlockSections(true)

        // Advance to t = 180s (3 min): East left W at 60s on its moving-approach
        // leg and is still moving freely toward M's default platform where Slow
        // stands. Slow's scheduled wait must remain active while East is moving.
        try world.advance(ticks: 3)
        let eastTrain = try XCTUnwrap(world.train(id: east))
        let slowTrain = try XCTUnwrap(world.train(id: slow))
        guard case .travellingToStop(1, _)? = eastTrain.execution else {
            return XCTFail("expected East travelling to M, got \(String(describing: eastTrain.execution))")
        }
        var memo = GameWorld.DirectionMemo()
        let nextStep = world.travelling(eastTrain, distance: 1, memo: &memo)
        XCTAssertTrue(
            nextStep.position != eastTrain.position || nextStep.cursor != eastTrain.movement.cursor,
            "East must still be moving freely toward M"
        )
        let cover = world.envelopeCover(of: eastTrain, memo: &memo)
        let blocker = world.holder(of: cover, except: east, holders: world.trackHolders(memo: &memo))
        XCTAssertEqual(blocker, slow)

        let overtakeWait = ScheduledTrafficWait(
            train: slow, station: SingleTrackMeet.middle, stop: 0, cycle: 0,
            other: east, otherStop: 1, otherCycle: 0,
            kind: .overtake, departure: GameTime(seconds: 780), clearance: 0
        )
        let plan = GameWorld.TrafficPlan(services: [], waits: [overtakeWait])
        let active = world.currentTrafficWait(slowTrain, plan: plan, memo: &memo)
        XCTAssertEqual(active, overtakeWait, "Slow must keep its scheduled wait while East is still moving")
    }
}
