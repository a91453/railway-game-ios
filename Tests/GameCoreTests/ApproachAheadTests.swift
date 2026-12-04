import Foundation
@testable import GameCore
import XCTest

/// Decision 1125: under traffic control with block sections, a service of
/// a line with runs on a long leg (decision 294) holds its route only
/// ``GameWorld/approachAhead`` ahead of its head, block by block as it
/// goes, so a train crossing its way far ahead of it goes first; and while it holds all that lets it hold, it waits for
/// nothing (``GameWorld/holdsItsApproach(_:memo:)``), so a train standing
/// between runs at the platform it is bound for is not yet in its way.
///
///                                  ┌── Zb (B's start)
///   P ──e1 (30 km)──────────────── J ──e2 (10 km)── Z (A's end)
///                                  └──e4── Y (B's end)
///
/// `e3` runs from Zb to J and `e4` on from J to Y, straight across J, 30 km
/// ahead of A and 10 km short of Z; A runs P → Z from 10:00, B Zb → Y from
/// 10:01.
final class ApproachAheadTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let z: StationID
        let y: StationID
        let a: TrainID
        let b: TrainID
    }

    private func at(_ minute: Int64) -> LineRunTime {
        LineRunTime(arrival: minute * 60, departure: minute * 60)
    }

    /// With `standing`, a train of no line stands at Z's platform.
    private func makeScene(standing: Bool = false) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 3_072_000, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 1_921_024, y: 8_192))
        let z = try world.buildTrackNode(at: WorldCoordinate(x: 2_561_024, y: 8_192))
        let zb = try world.buildTrackNode(at: WorldCoordinate(x: 1_985_024, y: 12_288))
        let y = try world.buildTrackNode(at: WorldCoordinate(x: 1_857_024, y: 4_096))
        try world.buildTrackEdge(from: p, to: j)   // e1
        try world.buildTrackEdge(from: j, to: z)   // e2
        try world.buildTrackEdge(from: zb, to: j)  // e3
        try world.buildTrackEdge(from: j, to: y)   // e4
        let pStation = try world.buildStation(named: "P", at: PlanPoint(x: 4_096, y: 10_240)).id
        let zStation = try world.buildStation(named: "Z", at: PlanPoint(x: 2_556_000, y: 4_096)).id
        let dStation = try world.buildStation(named: "Zb", at: PlanPoint(x: 1_980_000, y: 14_336)).id
        let yStation = try world.buildStation(named: "Y", at: PlanPoint(x: 1_860_000, y: 2_048)).id
        try world.addTrackPlatform(pStation, on: .edge(1), from: 2_048, to: 10_240)
        try world.addTrackPlatform(dStation, on: .edge(3), from: 2_048, to: 10_240)
        for (station, edge) in [(zStation, 2), (yStation, 4)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
            try world.addTrackPlatform(station, on: .edge(edge), from: length - 10_240, to: length - 2_048)
        }
        let lineA = try world.createLine(named: "A", stops: [pStation, zStation]).id
        try world.setLineRuns(lineA, to: [LineRun(from: 0, to: 1, times: [at(600), at(628)])])
        let lineB = try world.createLine(named: "B", stops: [dStation, yStation]).id
        try world.setLineRuns(lineB, to: [LineRun(from: 0, to: 1, times: [at(601), at(605)])])
        func train(_ name: String, on edge: Int, at offset: Int64 = 10_240, line: LineID?) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            if let line { try world.assignTrain(id, to: line) }
            return id
        }
        let a = try train("A", on: 1, line: lineA)
        let b = try train("B", on: 3, line: lineB)
        if standing {
            let length = try XCTUnwrap(world.trackEdge(.edge(2))?.length)
            _ = try train("C", on: 2, at: length - 2_048, line: nil)
        }
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        return Scene(world: world, z: zStation, y: yStation, a: a, b: b)
    }

    /// A, far from Z, holds no more than ``GameWorld/approachAhead`` of
    /// its route, and takes more of it as it goes.
    func testATrainOnALongLegHoldsOnlyItsReachAhead() throws {
        var scene = try makeScene()
        try scene.world.advance(ticks: 6)
        var before = try XCTUnwrap(scene.world.train(id: scene.a))
        XCTAssertNotNil(before.execution, "A has set off")
        for _ in 0..<4 {
            let held = try XCTUnwrap(scene.world.authorityLeft(of: before), "A holds its route only part of the way")
            XCTAssertLessThanOrEqual(held, GameWorld.approachReach)
            XCTAssertGreaterThan(held, 0)
            try scene.world.advance(ticks: 1)
            let after = try XCTUnwrap(scene.world.train(id: scene.a))
            XCTAssertLessThan(scene.world.routeLength(of: after), scene.world.routeLength(of: before), "A goes on")
            before = after
        }
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// B crosses A's way 30 km ahead of it and is at Y before A is near;
    /// A is at Z on time. (When A held all its leg but its last 4 km, B
    /// waited until A had passed J, some twenty minutes.)
    func testATrainCrossesItsWayFarAheadOfIt() throws {
        var scene = try makeScene()
        var bAtY: GameTime?, aAtZ: GameTime?
        for _ in 595..<635 {
            try scene.world.advance(ticks: 1)
            if bAtY == nil, scene.world.stationsStoppedAt(by: scene.b).contains(scene.y) { bAtY = scene.world.clock.now }
            if aAtZ == nil, scene.world.stationsStoppedAt(by: scene.a).contains(scene.z) { aAtZ = scene.world.clock.now }
        }
        let b = try XCTUnwrap(bAtY, "B reached Y")
        let a = try XCTUnwrap(aAtZ, "A reached Z")
        XCTAssertLessThanOrEqual(b.minute, 606, "B reached Y at minute \(b.minute), A at Z at \(a.minute)")
        XCTAssertLessThanOrEqual(a.minute, 628, "A reached Z at minute \(a.minute)")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// While A is far off, the train standing at Z's platform is not in
    /// its way and A waits for nothing; once A is near, it is.
    func testATrainFarOffWaitsForNothing() throws {
        var scene = try makeScene(standing: true)
        try scene.world.advance(ticks: 7)
        let far = try XCTUnwrap(scene.world.train(id: scene.a))
        XCTAssertNotNil(far.execution, "A has set off")
        XCTAssertGreaterThan(scene.world.routeLength(of: far), GameWorld.approachReach)
        var memo = GameWorld.DirectionMemo()
        XCTAssertTrue(scene.world.holdsItsApproach(far, memo: &memo))
        XCTAssertNil(scene.world.awaitedRoute(of: scene.a), "far off, A waits for nothing")
        XCTAssertEqual(scene.world.trainsInTheWay(memo: &memo), [], "far off, the train at Z is not in A's way")
        var near: Train?
        for _ in 0..<30 {
            try scene.world.advance(ticks: 1)
            let train = try XCTUnwrap(scene.world.train(id: scene.a))
            if scene.world.routeLength(of: train) <= GameWorld.approachReach / 2 {
                near = train
                break
            }
        }
        _ = try XCTUnwrap(near, "A came near Z")
        XCTAssertNotNil(scene.world.awaitedRoute(of: scene.a), "near Z, A waits for the train at its platform")
        var later = GameWorld.DirectionMemo()
        XCTAssertEqual(scene.world.trainsInTheWay(memo: &later).count, 1, "near Z, the train at its platform is in A's way")
    }

    /// The same, a minute at a time and at once.
    func testABatchMatchesMinutes() throws {
        let scene = try makeScene()
        var single = scene.world, batched = scene.world
        for _ in 0..<40 { try single.advance(ticks: 1) }
        try batched.advance(ticks: 40)
        XCTAssertEqual(batched, single)
    }
}
