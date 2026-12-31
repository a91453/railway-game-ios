@testable import GameCore
import XCTest

/// Decision 2091: the pieces of the network a line can be on
/// (``TrackPieces/pieces(of:)-(ServiceLine)``) have a platform of every one
/// of its stops, and there are none where no piece has.
final class TrackPiecesTests: XCTestCase {
    /// Tracks 64 m long, joined to nothing, at `count` heights of the plan.
    private func world(tracks count: Int) throws -> (world: GameWorld, tracks: [TrackEdgeID]) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts)
        )
        var tracks: [TrackEdgeID] = []
        for index in 0..<count {
            let y = Int64(index) * 8_192 + 4_096
            let from = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: y))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: 18_432, y: y))
            tracks.append(try world.buildTrackEdge(from: from, to: to))
        }
        return (world, tracks)
    }

    /// A station with a platform at `from` along each of `tracks`.
    private func station(_ name: String, at from: Int64, on tracks: [TrackEdgeID], in world: inout GameWorld) throws -> StationID {
        let id = try world.buildStation(named: name, at: PlanPoint(x: 2_048 + from, y: 1_024)).id
        for track in tracks { try world.addTrackPlatform(id, on: track, from: from, to: from + 4_096) }
        return id
    }

    func testALineBetweenTwoPiecesIsOnNone() throws {
        var (world, tracks) = try world(tracks: 2)
        let a = try station("A", at: 0, on: [tracks[0]], in: &world)
        let b = try station("B", at: 8_192, on: [tracks[1]], in: &world)
        let line = try world.createLine(named: "L", stops: [a, b])
        let pieces = TrackPieces(of: world.network)
        XCTAssertNotEqual(pieces.piece(of: tracks[0]), pieces.piece(of: tracks[1]))
        XCTAssertEqual(pieces.pieces(of: a).count, 1)
        XCTAssertEqual(pieces.pieces(of: line), [])
        XCTAssertNil(world.journey(of: line, service: 0), "nor can it be driven")
        XCTAssertEqual(world.linesOnTrack(of: a), [])
    }

    /// The first stops leave one piece, and a later one is not on it.
    func testALaterStopOnAnotherPieceLeavesNone() throws {
        var (world, tracks) = try world(tracks: 2)
        let a = try station("A", at: 0, on: tracks, in: &world)
        let b = try station("B", at: 5_120, on: [tracks[0]], in: &world)
        let c = try station("C", at: 10_240, on: [tracks[1]], in: &world)
        let line = try world.createLine(named: "L", stops: [a, b, c])
        XCTAssertEqual(TrackPieces(of: world.network).pieces(of: line), [])
    }

    func testALineIsOnEachPieceWithAllItsStops() throws {
        var (world, tracks) = try world(tracks: 3)
        let a = try station("A", at: 0, on: tracks, in: &world)
        let b = try station("B", at: 8_192, on: [tracks[0], tracks[2]], in: &world)
        let line = try world.createLine(named: "L", stops: [a, b])
        let pieces = TrackPieces(of: world.network)
        XCTAssertEqual(pieces.pieces(of: line), Set([tracks[0], tracks[2]].compactMap(pieces.piece(of:))))
        XCTAssertEqual(pieces.pieces(of: line).count, 2)
        XCTAssertEqual(world.linesOnTrack(of: b).map(\.id), [line.id])
    }
}
