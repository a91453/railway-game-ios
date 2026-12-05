import Foundation
@testable import GameCore
import XCTest

/// Decision 1163: under traffic control with block sections, a train
/// without a service standing on the way of a long leg's due run (decision
/// 294: the leg must be free, or trains to follow on, as far as the
/// approach of its stop before the run sets off) is in the way
/// (``GameWorld/trainsInTheWay(memo:)``) as it is in a service's way, so its
/// line sends it into a depot (decision 297) before the run is late. Not a
/// train at the platform the run is bound for, past the approach's start,
/// and not on a short leg, whose route clears block by block (decision 609).
///
///   P ──e1── J ──e2── Z
///
/// A runs P → Z from 10:00; C, of no line, stands on `e1` or at Z.
final class HeldLongLegDepartureTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let a: TrainID
        let c: TrainID
    }

    private enum Standing { case onTheWay, atTheEnd }

    /// `first` and `second` are the lengths of `e1` and `e2` in km.
    private func makeScene(first: Int64, second: Int64, standing: Standing, blockSections: Bool = true) throws -> Scene {
        let km: Int64 = 64_000
        var world = try GameWorld(
            bounds: WorldBounds(width: 3_072_000, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + first * km, y: 8_192))
        let z = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + (first + second) * km, y: 8_192))
        try world.buildTrackEdge(from: p, to: j)   // e1
        try world.buildTrackEdge(from: j, to: z)   // e2
        let pStation = try world.buildStation(named: "P", at: PlanPoint(x: 4_096, y: 10_240)).id
        let zStation = try world.buildStation(named: "Z", at: PlanPoint(x: (first + second) * km - 4_096, y: 4_096)).id
        try world.addTrackPlatform(pStation, on: .edge(1), from: 2_048, to: 10_240)
        let length = try XCTUnwrap(world.trackEdge(.edge(2))?.length)
        try world.addTrackPlatform(zStation, on: .edge(2), from: length - 10_240, to: length - 2_048)
        let line = try world.createLine(named: "A", stops: [pStation, zStation]).id
        try world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: 600 * 60, departure: 600 * 60), LineRunTime(arrival: 640 * 60, departure: 640 * 60),
        ])])
        func train(_ name: String, on edge: Int, at offset: Int64, line: LineID?) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            if let line { try world.assignTrain(id, to: line) }
            return id
        }
        let a = try train("A", on: 1, at: 10_240, line: line)
        let c = switch standing {
        case .onTheWay: try train("C", on: 1, at: first * km / 2, line: nil)
        case .atTheEnd: try train("C", on: 2, at: length - 2_048, line: nil)
        }
        try world.setTrafficControl(true)
        world.setBlockSections(blockSections)
        return Scene(world: world, a: a, c: c)
    }

    /// A's run is due and its leg of 40 km is not free: C, standing 15 km
    /// along it, is in its way. (Before, only once A was on its run, which
    /// the dispatcher's last resort saw to minutes after its time.)
    func testATrainStandingOnALongLegIsInTheWayOfItsDueRun() throws {
        var scene = try makeScene(first: 30, second: 10, standing: .onTheWay)
        try scene.world.advance(ticks: 6)
        XCTAssertNil(try XCTUnwrap(scene.world.train(id: scene.a)).execution, "A cannot be sent out")
        var memo = GameWorld.DirectionMemo()
        XCTAssertEqual(scene.world.heldRunDepartures(memo: &memo).map(\.train), [scene.a])
        XCTAssertEqual(scene.world.trainsInTheWay(memo: &memo), [scene.c])
    }

    /// C at the platform A is bound for, past where the approach of A's
    /// stop begins, does not keep A: A sets off, and no due run is held.
    func testATrainAtTheEndOfALongLegIsNotInTheWayOfItsDueRun() throws {
        var scene = try makeScene(first: 30, second: 10, standing: .atTheEnd)
        try scene.world.advance(ticks: 6)
        XCTAssertNotNil(try XCTUnwrap(scene.world.train(id: scene.a)).execution, "A has set off")
        var memo = GameWorld.DirectionMemo()
        XCTAssertEqual(scene.world.heldRunDepartures(memo: &memo).map(\.train), [])
        XCTAssertEqual(scene.world.trainsInTheWay(memo: &memo), [])
    }

    /// On a leg of 10 km, no long leg, a due run that cannot leave is as
    /// before no reason to send a train in with block sections (decision
    /// 609), and is one without them.
    func testAShortLegIsAsBefore() throws {
        var scene = try makeScene(first: 6, second: 4, standing: .onTheWay)
        try scene.world.advance(ticks: 6)
        var memo = GameWorld.DirectionMemo()
        XCTAssertEqual(scene.world.heldRunDepartures(memo: &memo).map(\.train), [])
        var without = try makeScene(first: 6, second: 4, standing: .onTheWay, blockSections: false)
        try without.world.advance(ticks: 6)
        XCTAssertNil(try XCTUnwrap(without.world.train(id: without.a)).execution, "A cannot be sent out")
        var other = GameWorld.DirectionMemo()
        XCTAssertEqual(without.world.heldRunDepartures(memo: &other).map(\.train), [without.a])
    }

    /// The same, a minute at a time and at once.
    func testABatchMatchesMinutes() throws {
        let scene = try makeScene(first: 30, second: 10, standing: .onTheWay)
        var single = scene.world, batched = scene.world
        for _ in 0..<20 { try single.advance(ticks: 1) }
        try batched.advance(ticks: 20)
        XCTAssertEqual(batched, single)
    }
}
