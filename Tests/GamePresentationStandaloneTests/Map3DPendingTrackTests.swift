import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2454: a real line bought is drawn at once, until the scene has it,
/// by ``Map3DBuildPreview/pendingBuilt(in:comparedTo:around:space:ground:most:)``.
/// Two lines of 492 km had a point every 0.7 m: 2,858,732 triangles in no
/// budget, 1.8 GB and 2.5 s of the main thread.
final class Map3DPendingTrackTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// A real line of 367 edges, and the same company before it.
    private func line() throws -> (world: GameWorld, before: GameWorld) {
        struct File: Decodable { let world: GameWorld }
        let url = Self.root.appendingPathComponent("SaveFixtures/v107-full-end-tung-chung.json")
        let world = try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).world
        return (world, GameWorld(bounds: world.bounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts)))
    }

    private func mesh(_ made: (world: GameWorld, before: GameWorld), around centre: PlanPoint, most: Int = Map3DBuildPreview.pendingMost,
                      asked: Counter = Counter()) -> Map3DBuildPreview.Mesh {
        Map3DBuildPreview.pendingBuilt(in: made.world, comparedTo: made.before, around: centre, space: .init(originX: 0, originY: 0),
                                       ground: { _, _ in asked.count += 1; return 0 }, most: most)
    }

    private final class Counter: @unchecked Sendable { var count = 0 }

    private func triangles(_ mesh: Map3DBuildPreview.Mesh) -> Int { (mesh.visibleTriangles.count + mesh.occludedTriangles.count) / 3 }

    private func start(of world: GameWorld) throws -> PlanPoint {
        let node = try XCTUnwrap(world.network.nodes.first).position
        return PlanPoint(x: node.x, y: node.y)
    }

    func testARealLineIsDrawnWithFewCornersAndFewGroundHeights() throws {
        let made = try line(), centre = try start(of: made.world), asked = Counter()
        let points = made.world.network.edges.reduce(0) { $0 + (made.world.trackGeometry(of: $1.id)?.points.count ?? 0) }
        let near = mesh(made, around: centre, asked: asked)
        XCTAssertGreaterThan(triangles(near), 0)
        // Every point was four triangles and a height of the ground.
        XCTAssertLessThan(triangles(near) * 3, points * 4)
        XCTAssertLessThan(asked.count * 3, points)
        // From afar every edge is still there, coarser and without sleepers.
        let far = mesh(made, around: PlanPoint(x: centre.x + 100_000 * 64, y: centre.y))
        XCTAssertLessThan(triangles(far), triangles(near))
        XCTAssertGreaterThanOrEqual(triangles(far), made.world.network.edges.count * 4)
        XCTAssertLessThan(far.visibleLines.count, near.visibleLines.count)
    }

    func testNoMoreIsDrawnThanTheMostAndTheNearestFirst() throws {
        let made = try line(), centre = try start(of: made.world)
        XCTAssertLessThanOrEqual(triangles(mesh(made, around: centre)), Map3DBuildPreview.pendingMost)
        let all = mesh(made, around: centre), some = mesh(made, around: centre, most: 400)
        XCTAssertGreaterThan(triangles(all), 400)
        XCTAssertGreaterThan(triangles(some), 0)
        XCTAssertLessThanOrEqual(triangles(some), 400)
        func reach(_ mesh: Map3DBuildPreview.Mesh) -> Float {
            mesh.visibleTriangles.map { hypotf($0.x - Float(centre.x) / 64, $0.z - Float(centre.y) / 64) }.max() ?? 0
        }
        XCTAssertLessThan(reach(some), reach(all))
        XCTAssertTrue(mesh(made, around: centre, most: 0).isEmpty)
    }

    func testThinnedTrackKeepsItsEndsAndItsLine() {
        // A curve of 200 m, a point every 0.7 m.
        let curve = (0...400).map { index -> WorldCoordinate in
            let angle = Double(index) * 0.7 / 200
            return WorldCoordinate(x: Int64(sin(angle) * 200 * 64), y: Int64((1 - cos(angle)) * 200 * 64), z: 0)
        }
        let thinned = Map3DBuildPreview.thinned(curve, step: Map3DBuildPreview.pendingStep)
        XCTAssertEqual(thinned.first, curve.first)
        XCTAssertEqual(thinned.last, curve.last)
        XCTAssertLessThan(thinned.count, curve.count / 10)
        for point in curve {
            let off = zip(thinned, thinned.dropFirst()).map {
                Map3DBuildPreview.distance(from: PlanPoint(x: point.x, y: point.y), toChordFrom: $0, to: $1)
            }.min() ?? .infinity
            XCTAssertLessThan(off, 0.1)
        }
        let two = Array(curve.prefix(2))
        XCTAssertEqual(Map3DBuildPreview.thinned(two, step: 8), two)
    }

    func testTheDistanceIsToTheStretchBetweenTheEnds() {
        let a = WorldCoordinate(x: 0, y: 0, z: 0), b = WorldCoordinate(x: 6_400, y: 0, z: 0)
        func away(_ x: Int64, _ y: Int64) -> Double { Map3DBuildPreview.distance(from: PlanPoint(x: x, y: y), toChordFrom: a, to: b) }
        XCTAssertEqual(away(3_200, 640), 10, accuracy: 1e-9)
        XCTAssertEqual(away(-640, 0), 10, accuracy: 1e-9)
        XCTAssertEqual(away(7_040, 0), 10, accuracy: 1e-9)
        XCTAssertEqual(Map3DBuildPreview.distance(from: PlanPoint(x: 64, y: 0), toChordFrom: a, to: a), 1, accuracy: 1e-9)
    }

    func testTheSquareLookedAtHasItsMiddleInIt() {
        for point in [PlanPoint(x: 0, y: 0), PlanPoint(x: 1_234_567, y: 98_765), PlanPoint(x: 65_535, y: 65_536)] {
            let square = Map3DToolBackdrop.square(at: point), middle = Map3DToolBackdrop.middle(of: square)
            XCTAssertEqual(Map3DToolBackdrop.square(at: middle), square)
            XCTAssertLessThanOrEqual(max(abs(middle.x - point.x), abs(middle.y - point.y)), 512 * 64)
        }
    }
}
