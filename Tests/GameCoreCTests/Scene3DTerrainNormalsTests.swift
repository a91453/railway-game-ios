import Foundation
@testable import GameCore
@testable import GameCoreC
import XCTest

/// Decision 2512: the ground of Android's 3D scene is lit as one surface, not
/// as each 120 m square's own face.
final class Scene3DTerrainNormalsTests: XCTestCase {
    private static let count = 84

    private func grid(_ count: Int, _ height: (Float, Float) -> Float) -> [SIMD3<Float>] {
        let heights = (0...count).flatMap { row in (0...count).map { height(Float($0) * 120, Float(row) * 120) } }
        return Scene3DBuilder.groundCornerNormals(heights: heights, count: count, step: 120)
    }

    func testASlopeFacesTheWayItFalls() {
        let slant = Float(0.5).squareRoot()
        // (falls toward, height, way up): x is east, z is south.
        let slopes: [(String, (Float, Float) -> Float, SIMD3<Float>)] = [
            ("east", { x, _ in -x }, SIMD3(slant, slant, 0)), ("west", { x, _ in x }, SIMD3(-slant, slant, 0)),
            ("south", { _, z in -z }, SIMD3(0, slant, slant)), ("north", { _, z in z }, SIMD3(0, slant, -slant)),
            ("nowhere", { _, _ in 37 }, SIMD3(0, 1, 0)),
        ]
        for (name, height, way) in slopes {
            let normals = grid(4, height)
            XCTAssertEqual(normals.count, 25)
            // The land's edges and corners too.
            for normal in normals {
                for axis in 0..<3 { XCTAssertEqual(normal[axis], way[axis], accuracy: 1e-5, name) }
            }
        }
    }

    func testARidgeIsRoundAndTheSmallestGridsAreSound() {
        let ridge = grid(4) { x, _ in 100 - abs(x - 240) }
        XCTAssertEqual(ridge[2].x, 0, accuracy: 1e-6)
        XCTAssertLessThan(ridge[1].x, 0)
        XCTAssertGreaterThan(ridge[3].x, 0)
        XCTAssertEqual(grid(1) { x, _ in -x }.count, 4)
        XCTAssertEqual(Scene3DBuilder.groundCornerNormals(heights: [5], count: 0, step: 120), [SIMD3(0, 1, 0)])
        XCTAssertEqual(Scene3DBuilder.groundCornerNormals(heights: [0, .nan, 0, 0], count: 1, step: 120).filter { !$0.y.isFinite }.count, 0)
    }

    /// Hills on the only land block of a small world, so the land ends in the scene.
    private func hills() throws -> GameWorld {
        var world = GameWorld(bounds: try WorldBounds(width: 131_072, height: 65_536), economy: GameEconomy(balance: 0))
        let side = GroundBlock.side
        try world.setGround(try (0..<2).map { block in
            let heights = (0..<side * side).map { index -> Int16 in
                let x = Double(block * (side - 1) + index % side), y = Double(index / side)
                return Int16(200 + 150 * sin(x / 5) * cos(y / 4))
            }
            return try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: block), heights: heights))
        })
        return world
    }

    func testTheHillsOfAWorldAreSmooth() throws {
        let mesh = Scene3DBuilder.build(world: try hills(), centerX: 0, centerZ: 0, radiusMetres: 2_000)
        let ground = mesh.vertices.prefix(Self.count * Self.count * 4)
        struct Place: Hashable { let x: Float, z: Float }
        var ways: [Place: RGVertex3D] = [:]
        var slanted = 0, alike = 0
        for vertex in ground {
            let way = decodeTangentNormal(tx: vertex.tx, ty: vertex.ty, tz: vertex.tz, tw: vertex.tw)
            XCTAssertEqual(way.nx * way.nx + way.ny * way.ny + way.nz * way.nz, 1, accuracy: 1e-3)
            XCTAssertGreaterThan(way.ny, 0)
            if way.ny < 0.99 { slanted += 1 }
            // The squares that meet at a corner face one way there.
            guard let first = ways.updateValue(vertex, forKey: Place(x: vertex.x, z: vertex.z)) else { continue }
            alike += 1
            XCTAssertTrue(first.tx == vertex.tx && first.ty == vertex.ty && first.tz == vertex.tz && first.tw == vertex.tw && first.y == vertex.y)
        }
        XCTAssertGreaterThan(slanted, 500)
        XCTAssertEqual(alike, Self.count * Self.count * 4 - (Self.count + 1) * (Self.count + 1))
        // Each triangle still turns upward, on the side its corners face.
        for at in stride(from: 0, to: Self.count * Self.count * 6, by: 3) {
            let (a, b, c) = (mesh.vertices[Int(mesh.indices[at])], mesh.vertices[Int(mesh.indices[at + 1])], mesh.vertices[Int(mesh.indices[at + 2])])
            XCTAssertGreaterThan((b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z), 0)
        }
    }

    func testWaterLiesFlat() throws {
        var world = GameWorld(bounds: try WorldBounds(width: 1_048_576, height: 1_048_576), economy: GameEconomy(balance: 0))
        world.setGeoAnchor(GeoAnchor(latitude: 250_485_450, longitude: 1_215_141_220))
        let mesh = Scene3DBuilder.build(world: world, centerX: -1_480, centerZ: 0, radiusMetres: 2_000)
        let up = encodeTangentQuaternion(nx: 0, ny: 1, nz: 0)
        let water = mesh.vertices.prefix(Self.count * Self.count * 4).filter { $0.surface == .water }
        XCTAssertFalse(water.isEmpty)
        XCTAssertTrue(water.allSatisfy { $0.tx == up.tx && $0.ty == up.ty && $0.tz == up.tz && $0.tw == up.tw })
    }
}
