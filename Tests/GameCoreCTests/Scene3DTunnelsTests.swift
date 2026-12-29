@testable import GameCore
@testable import GameCoreC
import XCTest

/// Decision 2403: what ``worldTunnels3D(_:_:_:_:_:_:)`` tells Android of the
/// tunnels, which the scene's mesh leaves out.
final class Scene3DTunnelsTests: XCTestCase {
    private struct Run {
        let opens: Int
        let points: [(x: Float, y: Float, z: Float)]
    }

    private static let unit = Double(WorldCoordinate.unitsPerMetre)

    private func makeWorld() throws -> GameWorld {
        GameWorld(bounds: try WorldBounds(width: 131_072, height: 65_536), economy: GameEconomy(balance: 1_000_000_000_000))
    }

    private func node(_ world: inout GameWorld, _ x: Int64, _ y: Int64, _ z: Int64 = 0) throws -> TrackNodeID {
        try world.buildTrackNode(at: WorldCoordinate(x: x * 64, y: y * 64, z: z * 64))
    }

    /// The runs within `radius` metres of `centre`, metres from the world's
    /// corner, as the C function writes them.
    private func runs(_ world: GameWorld, centre: (x: Double, y: Double) = (0, 0), radius: Float = 1_000_000) -> [Run] {
        let box = WorldBox(world: world), handle = Unmanaged.passRetained(box)
        defer { handle.release() }
        let east = Float(centre.x - box.sceneOrigin.x / Self.unit), south = Float(centre.y - box.sceneOrigin.y / Self.unit)
        let count = worldTunnels3D(handle.toOpaque(), east, south, radius, nil, 0)
        var numbers = [Float](repeating: .nan, count: Int(count))
        XCTAssertEqual(worldTunnels3D(handle.toOpaque(), east, south, radius, &numbers, count), count)
        var found: [Run] = [], at = 0
        while at < numbers.count {
            let points = Int(numbers[at])
            found.append(Run(opens: Int(numbers[at + 1]), points: (0..<points).map {
                let first = at + 2 + $0 * 3
                return (numbers[first] + Float(box.sceneOrigin.x / Self.unit), numbers[first + 1], numbers[first + 2] + Float(box.sceneOrigin.y / Self.unit))
            }))
            at += 2 + points * 3
        }
        XCTAssertEqual(at, numbers.count, "nothing left over")
        return found
    }

    func testATunnelOfTwoEdgesOpensOnlyAtItsMouths() throws {
        var world = try makeWorld()
        let nodes = try [100, 400, 700, 1_000, 1_300].map { try node(&world, $0, 500) }
        for (index, structure) in [TrackStructure.surface, .tunnel, .tunnel, .surface].enumerated() {
            try world.buildTrackEdge(from: nodes[index], to: nodes[index + 1], structure: structure)
        }
        let found = runs(world)
        XCTAssertEqual(found.map(\.opens), [1, 2], "not where the two meet underground")
        for (run, ends) in zip(found, [(Float(400), Float(700)), (700, 1_000)]) {
            XCTAssertEqual(try XCTUnwrap(run.points.first).x, ends.0, accuracy: 0.05)
            XCTAssertEqual(try XCTUnwrap(run.points.last).x, ends.1, accuracy: 0.05)
            for point in run.points {
                XCTAssertEqual(point.z, 500, accuracy: 0.05)
                XCTAssertEqual(point.y, Scene3DBuilder.railLift, accuracy: 0.05, "the rails, as the mesh and the cars have them")
            }
        }
    }

    /// A dead end underground and a world with no tunnel.
    func testADeadEndIsNoMouthAndOpenTrackIsNoTunnel() throws {
        var world = try makeWorld()
        let nodes = try [100, 400, 700].map { try node(&world, $0, 500) }
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .elevated)
        XCTAssertTrue(runs(world).isEmpty)
        try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .tunnel)
        XCTAssertEqual(runs(world).map(\.opens), [1])
        XCTAssertEqual(worldTunnels3D(nil, 0, 0, 1_000, nil, 0), 0)
    }

    /// Track that dives into the ground and comes up again is a tunnel for
    /// only part of each of its two edges.
    func testAnAutomaticEdgeOpensWhereItsSectionsChange() throws {
        var world = try makeWorld()
        let side = GroundBlock.side
        try world.setGround(try (0..<2).map {
            try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: $0), heights: [Int16](repeating: 20, count: side * side)))
        })
        let nodes = [try node(&world, 64, 500, 20), try node(&world, 960, 500, -10), try node(&world, 1_856, 500, 20)]
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .automatic)
        let found = runs(world)
        XCTAssertEqual(found.map(\.opens), [1, 2])
        let spans = world.network.edges.flatMap { edge in edge.sectionSpans.filter { $0.kind == .tunnel } }
        XCTAssertEqual(spans.count, 2)
        let mouth = try XCTUnwrap(found.first?.points.first), last = try XCTUnwrap(found.last?.points.last)
        XCTAssertGreaterThan(mouth.x, 100)
        XCTAssertLessThan(mouth.y, 20)
        XCTAssertEqual(mouth.x - 64, 1_856 - last.x, accuracy: 20, "the two halves are alike but for whole pricing lengths")
        XCTAssertEqual(try XCTUnwrap(found.first?.points.last).x, 960, accuracy: 0.05)
    }

    func testACurveKeepsItsShapeWithFewPoints() throws {
        var world = try makeWorld()
        let from = try node(&world, 400, 400), to = try node(&world, 600, 600)
        let k = 200 * 0.5522847
        func plan(_ x: Double, _ y: Double) -> PlanPoint { PlanPoint(x: Int64((x * Self.unit).rounded()), y: Int64((y * Self.unit).rounded())) }
        try world.buildTrackEdge(from: from, to: to, curve: .cubic(plan(400 + k, 400), plan(600, 600 - k)), structure: .tunnel)
        let points = try XCTUnwrap(runs(world).first).points
        XCTAssertGreaterThan(points.count, 15)
        XCTAssertLessThan(points.count, 30, "a quarter turn of 314 m, a point each 12 m or more")
        for (a, b) in zip(points, points.dropFirst()) {
            let middle = (x: Double(a.x + b.x) / 2 - 400, z: Double(a.z + b.z) / 2 - 600)
            XCTAssertEqual((middle.x * middle.x + middle.z * middle.z).squareRoot(), 200, accuracy: 0.6)
        }
    }

    func testOnlyWhatIsNearIsToldAndABufferTooSmallIsLeftAlone() throws {
        var world = try makeWorld()
        for x: Int64 in [200, 1_600] {
            let ends = [try node(&world, x, 500), try node(&world, x + 100, 500)]
            try world.buildTrackEdge(from: ends[0], to: ends[1], structure: .tunnel)
        }
        XCTAssertEqual(runs(world).count, 2)
        XCTAssertEqual(try XCTUnwrap(runs(world, centre: (250, 500), radius: 300).first).points[0].x, 200, accuracy: 0.05)
        XCTAssertEqual(runs(world, centre: (250, 500), radius: 300).count, 1)
        XCTAssertTrue(runs(world, centre: (900, 500), radius: 300).isEmpty)
        let handle = Unmanaged.passRetained(WorldBox(world: world))
        defer { handle.release() }
        var numbers = [Float](repeating: -1, count: 4)
        XCTAssertGreaterThan(worldTunnels3D(handle.toOpaque(), 0, 0, 1_000_000, &numbers, 4), 4)
        XCTAssertEqual(numbers, [-1, -1, -1, -1])
    }
}
