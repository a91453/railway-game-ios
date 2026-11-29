@testable import GameCore
@testable import GamePresentation
import XCTest

/// BUY-GROUND-BLOCKS (2026-11-29): a real line, bought, has the ground of
/// every block its track passes over read in. Before, the ground was read
/// under each edge's 16 m middles only, and the Taiwan High Speed Rail,
/// clipping a block's corner near Yangmei for 2 m between two of them, left
/// that block unread: the world had no ground there, though the heights
/// file had.
@MainActor
final class BoughtLineGroundTests: XCTestCase {
    /// A straight edge across the corner of block (1, 1), inside it for
    /// under 2 m: its middles all miss the block, the points read under it
    /// do not.
    func testGroundCoverReadsABlockAnEdgeClipsBetweenItsMiddles() throws {
        let metre = WorldCoordinate.unitsPerMetre, corner = Land.blockLength
        let clipped = LandBlock(row: 1, column: 1)
        func block(_ point: PlanPoint) -> LandBlock {
            LandBlock(row: Int(point.y / Land.blockLength), column: Int(point.x / Land.blockLength))
        }
        // Along x + y = 2 · corner + 1 m, from block (1, 0) to block (0, 1),
        // shifted along itself until the corner falls between two middles.
        var found = false
        for shift in stride(from: Int64(0), to: 16 * metre, by: Int(metre)) {
            let from = WorldCoordinate(x: corner - 300 * metre + shift, y: corner + 301 * metre - shift, z: 0)
            let to = WorldCoordinate(x: corner + 301 * metre + shift, y: corner - 300 * metre - shift, z: 0)
            let geometry = try XCTUnwrap(TrackGeometry(from: from, to: to, curve: .straight))
            let passes = stride(from: Int64(0), through: geometry.length, by: 8).contains {
                block(geometry.location(at: $0).position.plan) == clipped
            }
            guard passes, !NetworkBuilding.surveyedPoints(of: geometry).map(block).contains(clipped) else { continue }
            found = true
            XCTAssertTrue(NetworkBuilding.groundCover(of: geometry).map(block).contains(clipped), "shift \(shift)")
            // The middles first, as they were, and a point for each other
            // block round the corner, no more.
            let cover = NetworkBuilding.groundCover(of: geometry), surveyed = NetworkBuilding.surveyedPoints(of: geometry)
            XCTAssertEqual(Array(cover.prefix(surveyed.count)), surveyed)
            XCTAssertLessThanOrEqual(cover.count, surveyed.count + 2)
            XCTAssertTrue(Set(cover.map(block)).isSubset(of: [LandBlock(row: 0, column: 0), LandBlock(row: 1, column: 0), LandBlock(row: 0, column: 1), clipped]))
        }
        XCTAssertTrue(found, "some shift puts the corner between two middles")
    }

    /// The Taiwan High Speed Rail bought on the whole of Taiwan, as the
    /// launcher starts it: ground under every 2 m of its track.
    func testHighSpeedRailHasGroundUnderAllItsTrack() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == ThsrSaleTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let step = 2 * Int(WorldCoordinate.unitsPerMetre)
        var points = 0, unread: [PlanPoint] = []
        for edge in world.network.edges {
            let geometry = try XCTUnwrap(world.network.geometry(of: edge.id))
            for distance in stride(from: Int64(0), through: geometry.length, by: step) {
                let point = geometry.location(at: distance).position.plan
                points += 1
                if world.groundHeight(at: point) == nil { unread.append(point) }
            }
        }
        XCTAssertGreaterThan(points, 300_000, "the whole line")
        XCTAssertEqual(unread.count, 0, "unread ground at \(unread.prefix(5))")
    }
}
