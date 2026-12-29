import Foundation
@testable import GameCoreC
import XCTest

/// Decision 2403: Android finds the roads in the scene's mesh by how
/// ``Scene3DMesh/addBeam`` lays them (`RoadLand3D.read`): twelve vertices
/// each, four of ``RGVertexSurface/road`` on top, then its right side and its
/// left, all of a road's triangles in them and nothing else's.
final class Scene3DRoadLayoutTests: XCTestCase {
    func testARoadIsATopAndTwoSides() throws {
        let handle = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(handle) }
        let world = try XCTUnwrap(WorldBox.from(handle)).world
        let mesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 1_000)
        func surface(_ index: Int) -> UInt32 { mesh.vertices[index].meta & 0xFF }
        let tops = mesh.vertices.indices.filter { surface($0) == UInt32(RGVertexSurface.road.rawValue) }
        XCTAssertEqual(tops.count, 5 * 4, "five avenues")
        for first in stride(from: 0, to: tops.count, by: 4).map({ tops[$0] }) {
            XCTAssertTrue((4..<12).allSatisfy { surface(first + $0) == UInt32(RGVertexSurface.plain.rawValue) })
            let corner = Array(mesh.vertices[first..<first + 12])
            // Left and right at its start, right and left at its end.
            let start = (x: (corner[0].x + corner[1].x) / 2, z: (corner[0].z + corner[1].z) / 2)
            let end = (x: (corner[2].x + corner[3].x) / 2, z: (corner[2].z + corner[3].z) / 2)
            let along = (x: end.x - start.x, z: end.z - start.z), right = (x: corner[1].x - corner[0].x, z: corner[1].z - corner[0].z)
            XCTAssertEqual(along.x * right.x + along.z * right.z, 0, accuracy: 1)
            XCTAssertGreaterThan(along.x * right.z - along.z * right.x, 0, "its right is south of a road that runs east")
            // The right side is under the right edge, the left under the left.
            XCTAssertEqual([corner[4].x, corner[4].z], [corner[1].x, corner[1].z])
            XCTAssertEqual([corner[8].x, corner[8].z], [corner[3].x, corner[3].z])
            let own = UInt32(first)..<UInt32(first + 12)
            var triangles = 0
            for at in stride(from: 0, to: mesh.indices.count, by: 3) {
                let inside = mesh.indices[at..<at + 3].filter(own.contains).count
                XCTAssertTrue(inside == 0 || inside == 3)
                triangles += inside / 3
            }
            XCTAssertEqual(triangles, 6)
        }
    }
}
