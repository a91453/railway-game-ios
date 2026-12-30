import Foundation
@testable import GameCore
@testable import GameCoreC
import XCTest

/// Decision 2407: Android's viaduct piers keep off the track under them, as
/// iOS's do (`Map3DPierTracksTests`).
final class Scene3DPierTracksTests: XCTestCase {
    /// A line 40 m up from x 64 m to 960 m at y 512 m, and with `lower` one
    /// under it.
    private func piers(under lower: (from: (Int64, Int64), to: (Int64, Int64), rail: Int64)?) throws -> [(x: Float, z: Float, top: Float)] {
        var world = GameWorld(bounds: try WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 100_000_000_000))
        let tracks = [(from: (Int64(64), Int64(512)), to: (Int64(960), Int64(512)), rail: Int64(40))] + (lower.map { [$0] } ?? [])
        for track in tracks {
            let nodes = try [track.from, track.to].map { try world.buildTrackNode(at: WorldCoordinate(x: $0.0 * 64, y: $0.1 * 64, z: track.rail * 64)) }
            // Points along it, as a real line's track has.
            _ = try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        let origin = Scene3DBuilder.sceneOrigin(of: world)
        let mesh = Scene3DBuilder.build(world: world, centerX: Float(512 - origin.x / 64), centerZ: Float(512 - origin.y / 64), radiusMetres: 800)
        let walls = mesh.vertices.filter { $0.color == Scene3DPalette.pier }
        XCTAssertEqual(walls.count % 16, 0)
        return stride(from: 0, to: walls.count, by: 16).map { start in
            let box = walls[start..<start + 16]
            return (box.map(\.x).reduce(0, +) / 16 + Float(origin.x / 64), box.map(\.z).reduce(0, +) / 16 + Float(origin.y / 64), box.map(\.y).max() ?? 0)
        }
    }

    func testThePiersKeepOffTheTrackCrossingUnderThem() throws {
        let alone = try piers(under: nil)
        XCTAssertGreaterThan(alone.count, 0)
        let asked = try XCTUnwrap(alone.first { $0.x > 300 && $0.x < 700 })
        let across = Int64(asked.x.rounded())
        let crossed = try piers(under: ((across, 300), (across, 724), 6))
        XCTAssertEqual(crossed.count, alone.count, "none lost, none added")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(crossed.map { abs($0.x - Float(across)) }.min()), Scene3DPierTracks.halfGauge + Scene3DPierTracks.pier.along - 0.02)
        XCTAssertEqual(crossed.filter { pier in !alone.contains { $0.x == pier.x && $0.z == pier.z } }.count, 1, "the others stand where they did")
    }

    /// A line along under the whole of it: a portal's two legs and beam
    /// each, no leg on the rails.
    func testThePiersOverALineAlongUnderThemArePortals() throws {
        let alone = try piers(under: nil)
        let over = try piers(under: ((64, 512), (960, 512), 6))
        XCTAssertEqual(over.count, alone.count * 3)
        for leg in over where leg.top < 37 {
            XCTAssertGreaterThanOrEqual(abs(leg.z - 512), Scene3DPierTracks.halfGauge + Scene3DPierTracks.leg - 0.02)
        }
    }

    func testAPlaceIsTheNearestClearAlongTheLineThenAPortal() {
        var tracks = Scene3DPierTracks()
        let forward: (x: Float, z: Float) = (1, 0)
        tracks.add(.init(x: 0, y: 5, z: -50), .init(x: 0, y: 5, z: 50), half: 1.9)
        XCTAssertEqual(tracks.place(x: 20, z: 0, top: 13, forward: forward, room: 11), .init())
        // 1.9 m and the foot's 0.9: 3 m off the middle, the nearer way.
        XCTAssertEqual(tracks.place(x: 1, z: 0, top: 13, forward: forward, room: 11), .init(moved: 2))
        XCTAssertEqual(tracks.place(x: -1, z: 0, top: 13, forward: forward, room: 11), .init(moved: -2))
        // Not under it: the track at the pier's own height or over it.
        XCTAssertEqual(tracks.place(x: 1, z: 0, top: 5.5, forward: forward, room: 11), .init())
        // No room along: turned along the track, a leg each side of it.
        let portal = tracks.place(x: 0, z: 0, top: 13, forward: (0, 1), room: 11)
        XCTAssertEqual(portal, .init(legs: .init(left: 2.8, right: 2.8)))
    }
}
