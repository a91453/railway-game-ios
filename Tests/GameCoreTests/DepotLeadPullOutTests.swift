import Foundation
@testable import GameCore
import XCTest

/// Decision 1170: under traffic control with block sections, an empty
/// train leaves a depot's siding following the trains ahead only when it
/// can stand clear of the depot's lead (``GameWorld/standsOnDepotLead(_:_:authority:memo:)``):
/// the lead is one track both ways, and a train waiting on it keeps every
/// train bound for the depot out. Without block sections nothing changes.
///
///   B ──────e1──────── J ──e2── (M) ─────────── n3 ──e3── C
///   D ──e6── K ──e5── k2 ──e4──┘
///
/// S runs B → M → C from 10:00, slowly; T, in the depot, is wanted at M
/// for a run from there once S has gone on. `k2` ends a block on the
/// lead, and the next block of the line ends 1.5 km past J.
final class DepotLeadPullOutTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let m: StationID
        let depot: StationID
        let s: TrainID
        let t: TrainID
    }

    private static let lead: Set<TrackEdgeID> = [.edge(4), .edge(5)]

    private func makeScene(blockSections: Bool = true, returnRunFromC: Bool = false, deadheadIntoDepot: Bool = false) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 590), speed: .normal)
        )
        // Every turnout within 1 in 16 of straight on (see `TrackNodeEnd`).
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 50_176, y: 8_192))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 178_176, y: 8_192))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 219_136, y: 8_192))
        let k2 = try world.buildTrackNode(at: WorldCoordinate(x: 33_792, y: 7_168))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 17_408, y: 6_144))
        let d = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 6_144))
        try world.buildTrackEdge(from: start, to: j) // e1
        try world.buildTrackEdge(from: j, to: n3)    // e2
        try world.buildTrackEdge(from: n3, to: end)  // e3
        try world.buildTrackEdge(from: k2, to: j)    // e4
        try world.buildTrackEdge(from: k, to: k2)    // e5
        try world.buildTrackEdge(from: k, to: d)     // e6
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 10_240)).id
        try world.addTrackPlatform(b, on: .edge(1), from: 1_024, to: 9_216)
        let m = try world.buildStation(named: "M", at: PlanPoint(x: 80_000, y: 10_240)).id
        try world.addTrackPlatform(m, on: .edge(2), from: 25_600, to: 33_792)
        let c = try world.buildStation(named: "C", at: PlanPoint(x: 214_000, y: 10_240)).id
        let last = try XCTUnwrap(world.trackEdge(.edge(3))?.length)
        try world.addTrackPlatform(c, on: .edge(3), from: last - 10_240, to: last - 2_048)
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 4_096, y: 2_048)).id
        let siding = try XCTUnwrap(world.trackEdge(.edge(6))?.length)
        try world.addTrackPlatform(depot, on: .edge(6), from: siding - 10_240, to: siding - 2_048)
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "L", stops: [b, m, c]).id
        func time(_ minute: Int64) -> LineRunTime { LineRunTime(arrival: minute * 60, departure: minute * 60) }
        var runs = [
            LineRun(from: 0, to: 2, times: [time(600), time(606), time(630)]),
            LineRun(from: 1, to: 2, times: [time(Self.runFromM), time(Self.runFromM + 20)]),
        ]
        if returnRunFromC {
            // A return run from C within `runDepotLookahead` of S's arrival at
            // 630, as during a morning peak ramp-up: S turns back rather than
            // returning to the depot.
            runs.append(LineRun(from: 2, to: 0, times: [time(635), time(655), time(661)]))
        }
        try world.setLineRuns(line, to: runs)
        try world.setLineDepots(line, to: [depot])
        func train(_ name: String, on edge: Int, at offset: Int64, rate: Int64) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: rate)
            try world.assignTrain(id, to: line)
            return id
        }
        let s = try train("S", on: 1, at: 9_216, rate: 128)
        let t = try train("T", on: 6, at: siding - 2_048, rate: 256)
        if deadheadIntoDepot {
            let far = try world.buildTrackNode(at: WorldCoordinate(x: 235_520, y: 8_192))
            try world.buildTrackEdge(from: end, to: far) // e7
            let sidetrack = try world.buildStation(named: "E", at: PlanPoint(x: 230_000, y: 10_240)).id
            let e7 = try XCTUnwrap(world.trackEdge(.edge(7))?.length)
            try world.addTrackPlatform(sidetrack, on: .edge(7), from: 2_048, to: e7 - 2_048)
            let r = try world.purchaseTrain(named: "R").id
            try world.setTrainCars(r, to: 2)
            try world.placeTrain(r, at: .onEdge(TrackTraversal(edge: .edge(7), direction: .backward), offset: e7 - 2_048))
            try world.setTrainContinuation(r, along: [], stoppingAt: e7 - 2_048)
            try world.setTrainMovementRate(r, to: 256)
            try world.setTrainTimetable(r, to: [
                ScheduledStop(station: sidetrack, arrival: GameTime(minutes: 640), departure: GameTime(minutes: 640)),
                ScheduledStop(station: depot, arrival: GameTime(minutes: 660), departure: GameTime(minutes: 660)),
            ])
            try world.startTrainService(r)
            if let index = world.trains.firstIndex(where: { $0.id == r }) {
                world.trains[index].isDeadheading = true
            }
        }
        try world.setTrafficControl(true)
        world.setBlockSections(blockSections)
        return Scene(world: world, m: m, depot: depot, s: s, t: t)
    }

    /// When the run from M leaves, in minutes: T is sent out of the depot
    /// for it while S is still in the block past J. Without the rule T
    /// follows S onto the lead and stands there two minutes; a later run
    /// sends T after S has gone, with the whole way free.
    private static let runFromM: Int64 = 609

    /// The minutes T stood still with its head on the lead, and whether it
    /// came to M, playing an hour.
    private func play(_ scene: inout Scene, trace: Bool = false) throws -> (onLead: Int, arrived: Bool, waited: Bool) {
        var onLead = 0, arrived = false, waited = false
        var before = scene.world.train(id: scene.t)?.position
        for _ in 0..<60 {
            try scene.world.advance(ticks: 1)
            let train = try XCTUnwrap(scene.world.train(id: scene.t))
            if case .onEdge(let traversal, _)? = train.position, Self.lead.contains(traversal.edge), train.position == before { onLead += 1 }
            // Out of the depot's timetable, still on its siding past its
            // time to leave: kept there.
            if train.isDeadheading, case .waitingAtStop(0, _)? = train.execution, scene.world.stationsStoppedAt(by: scene.t).contains(scene.depot),
               let leaves = train.timetable.first?.departure, scene.world.clock.now > leaves { waited = true }
            if scene.world.stationsStoppedAt(by: scene.t).contains(scene.m) { arrived = true }
            if trace {
                let other = try XCTUnwrap(scene.world.train(id: scene.s))
                print("TRACE \(scene.world.clock.now.minute) T \(String(describing: train.position)) \(String(describing: train.execution)) dead \(train.isDeadheading) | S \(String(describing: other.position)) \(String(describing: other.execution))")
            }
            before = train.position
        }
        return (onLead, arrived, waited)
    }

    /// With block sections T stays on its siding while following S would
    /// leave it standing on the lead, and comes out once it can stand on
    /// the line.
    func testATrainOutOfTheDepotNeverStandsOnItsLead() throws {
        var scene = try makeScene()
        let played = try play(&scene, trace: ProcessInfo.processInfo.environment["DEPOT_LEAD_TRACE"] != nil)
        XCTAssertTrue(played.waited, "T was kept on its siding past its time to leave")
        XCTAssertEqual(played.onLead, 0, "T never stood on the depot's lead")
        XCTAssertTrue(played.arrived, "T came to M")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Minute by minute and in one batch end alike.
    func testABatchEndsWhereMinutesDo() throws {
        let scene = try makeScene()
        var single = scene.world
        for _ in 0..<60 { try single.advance(ticks: 1) }
        var batched = scene.world
        try batched.advance(ticks: 60)
        XCTAssertEqual(batched, single)
    }

    /// Decision 1207: when every active service has a next run within
    /// `runDepotLookahead` and no train is returning to the depot (as during
    /// a morning peak ramp-up on Hong Kong SIL/TCL), T is not kept on its
    /// siding past its scheduled departure time.
    func testPullOutIsNotHeldWhenNoTrainIsReturningToDepot() throws {
        var scene = try makeScene(returnRunFromC: true)
        let played = try play(&scene, trace: ProcessInfo.processInfo.environment["DEPOT_LEAD_TRACE"] != nil)
        XCTAssertFalse(played.waited, "T was not kept on its siding when no train returns to the depot")
        XCTAssertTrue(played.arrived, "T came to M")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 1207: even when other services turn back at their ends, if
    /// another train is deadheading back into the depot, T stays on its
    /// siding until it can clear the single lead.
    func testPullOutIsHeldWhenAnotherTrainIsDeadheadingIntoDepot() throws {
        var scene = try makeScene(returnRunFromC: true, deadheadIntoDepot: true)
        let played = try play(&scene, trace: ProcessInfo.processInfo.environment["DEPOT_LEAD_TRACE"] != nil)
        XCTAssertTrue(played.waited, "T was kept on its siding while another train is returning to the depot")
        XCTAssertEqual(played.onLead, 0, "T never stood on the depot's lead")
        XCTAssertTrue(played.arrived, "T came to M")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 1207: minute by minute and in one batch end alike when no
    /// train returns to the depot.
    func testBatchEndsWhereMinutesDoWithoutIncomingTrain() throws {
        let scene = try makeScene(returnRunFromC: true)
        var single = scene.world
        for _ in 0..<60 { try single.advance(ticks: 1) }
        var batched = scene.world
        try batched.advance(ticks: 60)
        XCTAssertEqual(batched, single)
    }
}
