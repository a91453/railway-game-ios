import Foundation
@testable import GameCore
import XCTest

/// Decision 1701: a train on its way into a depot whose siding a train
/// out of service came to stand on changes to any free siding of the
/// depot (``GameWorld/berthChange(memo:)``), however much further than
/// ``GameWorld/detourAllowance`` it lies: the sidings of a depot on its
/// real tracks lie further apart than that, and one is as good as another.
///
///   W ── S ─────────e3───────── q ──e4── A (near siding)
///                                └────────e5──────────── B (far siding)
final class DepotBerthChangeAnySidingTests: XCTestCase {
    func testATrainBehindASpareOnItsSidingTakesTheFarOne() throws {
        for blockSections in [true, false] {
            var world = try GameWorld(
                bounds: WorldBounds(width: 262_144, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
                clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
            )
            let first = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
            let p0 = try world.buildTrackNode(at: WorldCoordinate(x: 17_408, y: 8_192))
            let p = try world.buildTrackNode(at: WorldCoordinate(x: 33_792, y: 8_192))
            let q = try world.buildTrackNode(at: WorldCoordinate(x: 140_288, y: 8_192))
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 156_672, y: 8_192))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 254_976, y: 11_776))
            try world.buildTrackEdge(from: first, to: p0) // e1
            try world.buildTrackEdge(from: p0, to: p)     // e2
            try world.buildTrackEdge(from: p, to: q)      // e3
            try world.buildTrackEdge(from: q, to: a)      // e4, the near siding
            try world.buildTrackEdge(from: q, to: b)      // e5, the far siding
            let w = try world.buildStation(named: "W", at: PlanPoint(x: 4_096, y: 10_240)).id
            try world.addTrackPlatform(w, on: .edge(1), from: 1_024, to: 9_216)
            let s = try world.buildStation(named: "S", at: PlanPoint(x: 24_000, y: 10_240)).id
            try world.addTrackPlatform(s, on: .edge(2), from: 6_144, to: 14_336)
            let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 150_000, y: 2_048)).id
            try world.addTrackPlatform(depot, on: .edge(4), from: 6_144, to: 14_336)
            let far = try XCTUnwrap(world.trackEdge(.edge(5))?.length)
            try world.addTrackPlatform(depot, on: .edge(5), from: far - 10_240, to: far - 2_048)
            try world.setStationDepot(depot, to: true)
            let line = try world.createLine(named: "L", stops: [w, s]).id
            try world.setLineRuns(line, to: [LineRun(from: 1, to: 0, times: [
                LineRunTime(arrival: 1_380 * 60, departure: 1_380 * 60), LineRunTime(arrival: 1_395 * 60, departure: 1_395 * 60),
            ])])
            try world.setLineDepots(line, to: [depot])
            func place(_ name: String, at position: TrainPosition) throws -> TrainID {
                let id = try world.purchaseTrain(named: name).id
                try world.setTrainCars(id, to: 2)
                try world.placeTrain(id, at: position)
                if case .onEdge(_, let offset) = position { try world.setTrainContinuation(id, along: [], stoppingAt: offset) }
                try world.setTrainMovementRate(id, to: 256)
                try world.assignTrain(id, to: line)
                return id
            }
            let train = try place("T", at: .onEdge(TrackTraversal(edge: .edge(2), direction: .forward), offset: 14_336))
            // A spare stands on the near siding.
            _ = try place("U", at: .onEdge(TrackTraversal(edge: .edge(4), direction: .forward), offset: 14_336))
            try world.setTrafficControl(true)
            world.setBlockSections(blockSections)
            // The far siding is further than the allowance beyond the near one.
            XCTAssertGreaterThan(far - 2_048 - 14_336, GameWorld.detourAllowance)

            // Sent into the depot it sets off for the far siding, the free
            // one (decision 221). Its way is then set for the near one by
            // hand, as the traffic plan's way may be, which costs the
            // stations on the way and not the sidings.
            var turned = false
            for _ in 0..<240 where !turned {
                try world.advance(ticks: 1)
                let moving = try XCTUnwrap(world.train(id: train))
                guard moving.isDeadheading, case .travellingToStop? = moving.execution, let position = moving.position else { continue }
                XCTAssertEqual(moving.movement.edges.last, .edge(5), "block sections \(blockSections)")
                let near = Set(world.berths(of: depot, length: moving.length).filter { $0.traversal.edge == .edge(4) })
                let way = try XCTUnwrap(world.path(from: position, toStation: depot, length: moving.length, eligible: near, keepingLeft: false, avoiding: []))
                let index = try XCTUnwrap(world.trains.firstIndex { $0.id == train })
                world.follow(way, &world.trains[index])
                turned = true
            }
            XCTAssertTrue(turned, "it was sent into the depot, block sections \(blockSections)")
            for _ in 0..<120 { try world.advance(ticks: 1) }
            let stood = try XCTUnwrap(world.train(id: train))
            XCTAssertNil(stood.execution, "block sections \(blockSections)")
            guard case .onEdge(let traversal, _)? = stood.position else { return XCTFail("off the track") }
            XCTAssertEqual(traversal.edge, .edge(5), "on the far siding, block sections \(blockSections)")
            XCTAssertTrue(world.deadlockedTrains().isEmpty)
            XCTAssertEqual(WorldInvariants.violations(in: world), [])
        }
    }
}
