import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Report (decision 1100), run only on request: the bought Yilan Line's
/// tunnel portals, and how many points of ground or earth stand 0.6–5 m
/// over the rails round each (the owner's "hillside fallen onto the line").
/// `TUNNEL_PORTAL_REPORT=1 swift test --skip-build --filter
/// Map3DTunnelPortalReportTests` (some 5 minutes); `TUNNEL_PORTAL_ONLY=n`
/// looks at portal n alone.
@MainActor
final class Map3DTunnelPortalReportTests: XCTestCase {
    func testYilanPortals() throws {
        guard ProcessInfo.processInfo.environment["TUNNEL_PORTAL_REPORT"] != nil else { throw XCTSkip("report") }
        let session = try YilanLineSaleTests.game()
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.map(\.id) == [YilanLineSaleTests.id] })
        let real = try XCTUnwrap(listing.bundle.lines.first)
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let offer = session.realLineOffer(for: real)
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        let world = session.world
        let snapshot = world.railwaySnapshot()
        let metre = Map3DScene.Builder.metre
        var zero = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 1, maxY: 1), world: world, heights: session.heights)
        let portals = Map3DScene.Builder.portals(zero.portalEnds(snapshot))
        print("REPORT portals: \(portals.count)")
        let only = ProcessInfo.processInfo.environment["TUNNEL_PORTAL_ONLY"].flatMap(Int.init)
        for (number, portal) in portals.enumerated() where only == nil || only == number {
            let wx = Double(portal.point.x) * metre, wy = Double(portal.point.z) * metre
            let grid = Map3DStreaming(originX: wx, originY: wy, map: WorldRegion(bounds: world.bounds))
            var builder = Map3DScene.Builder(originX: wx, originY: wy, region: WorldRegion(minX: wx, minY: wy, maxX: wx + 1, maxY: wy + 1),
                                             world: world, heights: session.heights)
            let cover = Map3DTrackCover(snapshot, builder: &builder)
            let keys = (-1...0).flatMap { row in (-1...0).map { Map3DStreaming.Key(column: $0, row: row) } }
            let chunks = Map3DScene.chunks(keys, of: grid, world: world, snapshot: snapshot, heights: session.heights, railways: session.railways,
                                           trackCover: cover)
            // The portal in this scene: at the origin.
            let origin = Map3DPoint(0, portal.point.y, 0)
            let t = portal.into
            // Track points near the portal: pieces within 60 m.
            var probes: [(p: Map3DPoint, d: Float)] = []
            for piece in cover.pieces {
                let mid = (piece.a + piece.b) * 0.5
                guard Map3DPoint(mid.x, 0, mid.z).length < 70 else { continue }
                let along = piece.b - piece.a
                let steps = max(1, Int(along.length.rounded(.up)))
                for s in 0...steps {
                    let p = piece.a + along * (Float(s) / Float(steps))
                    for off: Float in [-1.2, 0, 1.2] {
                        let a = Map3DMesh.acrossDirections([piece.a, piece.b])[0]
                        probes.append((p + a * off, (p - origin).dot(t)))
                    }
                }
            }
            var hits: [String] = []
            for chunk in chunks {
                let mesh = chunk.mesh
                var index = 0
                while index + 2 < mesh.indices.count {
                    defer { index += 3 }
                    let c = (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] }
                    let xs = c.map(\.x), zs = c.map(\.z)
                    guard xs.max()! > -80, xs.min()! < 80, zs.max()! > -80, zs.min()! < 80 else { continue }
                    let ax = c[0].x, az = c[0].z, bx = c[1].x, bz = c[1].z, cx = c[2].x, cz = c[2].z
                    let det = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)
                    guard abs(det) > 1e-6 else { continue }
                    for probe in probes {
                        let p = probe.p
                        guard p.x >= xs.min()! - 0.01, p.x <= xs.max()! + 0.01, p.z >= zs.min()! - 0.01, p.z <= zs.max()! + 0.01 else { continue }
                        let l1 = ((bz - cz) * (p.x - cx) + (cx - bx) * (p.z - cz)) / det
                        let l2 = ((cz - az) * (p.x - cx) + (ax - cx) * (p.z - cz)) / det
                        let l3 = 1 - l1 - l2
                        guard l1 >= 0, l2 >= 0, l3 >= 0 else { continue }
                        let y = l1 * c[0].y + l2 * c[1].y + l3 * c[2].y
                        let over = y - p.y
                        if over > 0.6 && over < 5.0 {
                            hits.append(String(format: "t=(%.2f,%.2f) d=%.1f over=%.2f colour=%08x n=(%.2f,%.2f,%.2f) at(%.1f,%.1f)", t.x, t.z, probe.d, over, c[0].color, c[0].nx, c[0].ny, c[0].nz, p.x, p.z))
                        }
                    }
                }
            }
            let ground = zero.drawnGround(x: portal.point.x, z: portal.point.z) - portal.point.y
            print("REPORT #\(number) at world (\(Int(wx / metre)), \(Int(wy / metre))) half \(portal.halfWidth) ground over rails \(ground) hits \(hits.count)")
            for line in Set(hits).sorted().prefix(30) { print("REPORT   \(line)") }
        }
    }
}
