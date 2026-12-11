import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1297 (ONTRACK-SET-ORDER): `RealLineLaying.onTrack(nearest:among:in:)`
/// iterates `edges.sorted()` so exact distance ties always pick the lowest
/// `TrackEdgeID` deterministically, independent of `Set` hash order.
final class RealLineJoiningTests: XCTestCase {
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
