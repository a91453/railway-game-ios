import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1297 (ONTRACK-SET-ORDER): `RealLineLaying.onTrack(nearest:among:in:)`
/// iterates `edges.sorted()` so exact distance ties always pick the lowest
/// `TrackEdgeID` deterministically, independent of `Set` hash order.
final class RealLineJoiningTests: XCTestCase {
    func testCorridorCutsScreenBeforePricingAndIsolateEachTrial() throws {
        let metre = WorldCoordinate.unitsPerMetre
        var world = GameWorld(bounds: .standard, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        func point(_ metres: Int64, y: Int64 = 0) -> WorldCoordinate {
            WorldCoordinate(x: 4096 + metres * metre, y: 4096 + y * metre)
        }
        let start = try world.buildTrackNode(at: point(0))
        let end = try world.buildTrackNode(at: point(240))
        let edge = try world.buildTrackEdge(from: start, to: end)
        var copies = 0
        var cuts = RealLineLaying.CorridorCuts(in: world) {
            copies += 1
            return $0.pricingCopy()
        }
        XCTAssertTrue(cuts.mayBeCut(near: point(0), far: point(240)))
        XCTAssertFalse(cuts.mayBeCut(near: point(60, y: 2), far: point(120)))
        XCTAssertFalse(cuts.mayBeCut(near: point(1), far: point(120)))
        XCTAssertFalse(cuts.mayBeCut(near: point(0), far: point(239)))
        XCTAssertEqual(copies, 0)
        XCTAssertTrue(cuts.mayBeCut(near: point(60, y: 1), far: point(60)), "the first cut supplies the second node")
        XCTAssertTrue(cuts.mayBeCut(near: point(0), far: point(60)))

        // Compare both directions with independent, unfiltered trials.
        // The second cut must see the first cut's pieces, the next trial
        // must not. A point exactly a metre away is still in reach.
        func reference(_ near: WorldCoordinate, _ far: WorldCoordinate) -> Bool {
            var trial = world.pricingCopy()
            for at in [near, far] where !trial.network.nodes.contains(where: { $0.position == at }) {
                guard let under = RealLineLaying.edge(under: at, in: trial),
                      (try? trial.splitTrackEdge(under.edge, at: under.distance)) != nil else { return false }
            }
            return true
        }
        // Decision 1889: the copy it takes by itself leaves the passengers
        // alone, and answers the same.
        var byItself = RealLineLaying.CorridorCuts(in: world)
        for direction in [Int64(1), -1] {
            for step in 0..<RealLineLaying.corridorTries {
                let x = 120 + direction * Int64(step)
                let near = point(x, y: step == 0 ? 1 : 0)
                let far = point(x + direction * (step.isMultiple(of: 2) ? 1 : 40))
                let expected = reference(near, far)
                XCTAssertEqual(expected, !step.isMultiple(of: 2))
                XCTAssertEqual(cuts.mayBeCut(near: near, far: far), expected)
                XCTAssertEqual(byItself.mayBeCut(near: near, far: far), expected)
            }
        }
        XCTAssertEqual(copies, 1)
        XCTAssertEqual(world.network.edges.map(\.id), [edge])
    }

    func testCorridorSamplesKeepTheFirstTieAndTheMinimumCutDistance() throws {
        let metre = WorldCoordinate.unitsPerMetre
        var world = GameWorld(bounds: .standard, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 4096, y: 4096))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 4096 + 120 * metre, y: 4096))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let samples = RealLineLaying.TrackSamples([edge], in: world)
        func sample(_ distance: Int64) throws -> RealLineLaying.OnTrack {
            let point = WorldVector(x: Double(4096 + distance), y: 4096)
            return try XCTUnwrap(samples.abreast(of: point, way: WorldVector(x: 1, y: 0), reach: Double(metre)).first?.on)
        }
        let minimum = GameWorld.minimumSplitPiece
        XCTAssertFalse(try sample(minimum - metre / 8).cuts)
        let tied = try sample(minimum + metre / 16)
        XCTAssertEqual(tied.at.x, 4096 + minimum, "halfway between fine samples, keep the earlier one")
        XCTAssertTrue(tied.cuts)
    }

    func testOnTrackBreaksExactDistanceTiesDeterministicallyByTrackEdgeID() throws {
        let metre = Int64(RealLineAcquisition.metre)
        var world = GameWorld(
            bounds: try WorldBounds(width: 32_768, height: 32_768),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .paused)
        )

        // Pair 1: lower ID on the south side (y = 4096), higher ID 5 m north (y = 4096 + 320).
        // Midpoint at y = 4096 + 160 is exactly 2.5 m (<= 3 m) from both edges.
        let a0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 4_096))
        let a1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 4_096))
        let lowerA = try world.buildTrackEdge(from: a0, to: a1)

        let b0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 4_096 + 5 * metre))
        let b1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 4_096 + 5 * metre))
        let higherA = try world.buildTrackEdge(from: b0, to: b1)
        XCTAssertLessThan(lowerA, higherA)

        // Pair 2: lower ID on the north side (y = 12288 + 5 m), higher ID on the south side (y = 12288).
        let c0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 12_288 + 5 * metre))
        let c1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 12_288 + 5 * metre))
        let lowerB = try world.buildTrackEdge(from: c0, to: c1)

        let d0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 12_288))
        let d1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 12_288))
        let higherB = try world.buildTrackEdge(from: d0, to: d1)
        XCTAssertLessThan(lowerB, higherB)

        let midA = WorldVector(x: Double(4_096 + 60 * metre), y: Double(4_096) + 2.5 * RealLineAcquisition.metre)
        let midB = WorldVector(x: Double(4_096 + 60 * metre), y: Double(12_288) + 2.5 * RealLineAcquisition.metre)

        // Vary insertion orders and extraneous non-existent IDs to exercise different Set bucket layouts.
        for extra in 0..<16 {
            let padding = (0..<extra).map { TrackEdgeID.edge(1_000 + $0) }
            let setAForward = Set([lowerA, higherA] + padding)
            let setAReverse = Set(([higherA, lowerA] + padding).reversed())
            let setBForward = Set([lowerB, higherB] + padding)
            let setBReverse = Set(([higherB, lowerB] + padding).reversed())

            let pickedAForward = try XCTUnwrap(RealLineLaying.onTrack(nearest: midA, among: setAForward, in: world))
            let pickedAReverse = try XCTUnwrap(RealLineLaying.onTrack(nearest: midA, among: setAReverse, in: world))
            XCTAssertEqual(pickedAForward.edge, lowerA, "lower TrackEdgeID must win tie (padding=\(extra))")
            XCTAssertEqual(pickedAReverse.edge, lowerA, "lower TrackEdgeID must win tie in reverse set (padding=\(extra))")

            let pickedBForward = try XCTUnwrap(RealLineLaying.onTrack(nearest: midB, among: setBForward, in: world))
            let pickedBReverse = try XCTUnwrap(RealLineLaying.onTrack(nearest: midB, among: setBReverse, in: world))
            XCTAssertEqual(pickedBForward.edge, lowerB, "lower TrackEdgeID must win tie regardless of side (padding=\(extra))")
            XCTAssertEqual(pickedBReverse.edge, lowerB, "lower TrackEdgeID must win tie in reverse set (padding=\(extra))")
        }
    }
}
