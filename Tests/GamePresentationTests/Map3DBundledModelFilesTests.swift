import Foundation
@testable import GamePresentation
import XCTest

/// Every `.m3dmodel` the app bundles is a mesh the 3D map can draw right:
/// no triangle without area, every triangle wound the way its neighbours
/// are, and the whole facing out. The map draws both sides of a triangle
/// but lights it by its winding, so one wound the wrong way shows its
/// inside (2026-10-29: the trucks' Meshy models had holes and turned
/// faces, black on the device at night; the Kenney tank was inside out).
final class Map3DBundledModelFilesTests: XCTestCase {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources/Models")

    static func bundled() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "m3dmodel" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// A corner, exactly as the file has it: shared corners are written
    /// with the same bits.
    struct Corner: Hashable {
        let x: UInt32, y: UInt32, z: UInt32
        init(_ p: Map3DPoint) { (x, y, z) = (p.x.bitPattern, p.y.bitPattern, p.z.bitPattern) }
    }

    struct Mesh {
        let fileTriangles: Int
        let triangles: [[Map3DPoint]]

        init(_ url: URL) throws {
            let bytes = try Data(contentsOf: url)
            fileTriangles = bytes.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 8, as: UInt32.self).littleEndian) }
            let model = try Map3DModelFile(decoding: bytes, named: url.lastPathComponent).model
            triangles = stride(from: 0, to: model.vertices.count, by: 3).map { start in (0..<3).map { model.vertices[start + $0].position } }
        }

        /// The edges two triangles share that both walk the same way: one
        /// of the two is turned round. A triangle with a twin the other
        /// way round over the same corners (a leaf card drawn from both
        /// sides) is left out; so are edges more than two triangles share.
        var edgesWoundAlike: Int {
            let corners = triangles.map { $0.map(Corner.init) }
            var faces: [Set<Corner>: Int] = [:]
            for c in corners { faces[Set(c), default: 0] += 1 }
            var walks: [Set<Corner>: [(from: Corner, to: Corner, single: Bool)]] = [:]
            for c in corners {
                for k in 0..<3 { walks[[c[k], c[(k + 1) % 3]], default: []].append((c[k], c[(k + 1) % 3], faces[Set(c)] == 1)) }
            }
            return walks.values.filter { $0.count == 2 && $0[0].single && $0[1].single && $0[0].from == $0[1].from }.count
        }

        /// The volume the triangles wind round, cubic metres: below 0 when
        /// they face in.
        var signedVolume: Float {
            triangles.reduce(0) { $0 + $1[0].dot($1[1].cross($1[2])) / 6 }
        }

        /// The length of the edges only one triangle has, metres: the
        /// rims of the mesh's holes.
        var openEdges: Float {
            var walks: [Set<Corner>: (count: Int, length: Float)] = [:]
            for t in triangles {
                for k in 0..<3 {
                    let a = t[k], b = t[(k + 1) % 3], key: Set<Corner> = [Corner(a), Corner(b)]
                    walks[key, default: (0, (b - a).length)].count += 1
                }
            }
            return walks.values.filter { $0.count == 1 }.reduce(0) { $0 + $1.length }
        }
    }

    func testEveryBundledModelIsDrawnTheRightWayOut() throws {
        let files = try Self.bundled()
        XCTAssertEqual(files.count, 0, "no .m3dmodel files remain in RailwayGameApp/Resources/Models after decision 1085")
    }

    /// Decision 1085: the 10 Taipei temples and church moved from `.m3dmodel`
    /// to individual registered palette-indexed Swift landmarks keep zero
    /// edges wound against their neighbours.
    func testEveryConvertedTaipeiTempleMeshIsWoundConsistently() {
        XCTAssertEqual(Map3DTaipeiTemples.registrations.count, 10)
        for landmark in Map3DTaipeiTemples.registrations {
            for (suffix, full) in [("", true), ("-far", false)] {
                let model = landmark.model(full: full)
                let triangles = stride(from: 0, to: model.indices.count, by: 3).map { start in
                    (0..<3).map { model.vertices[Int(model.indices[start + $0])].position }
                }
                let mesh = Mesh(fileTriangles: triangles.count, triangles: triangles)
                XCTAssertGreaterThan(mesh.triangles.count, 0, "\(landmark.id)\(suffix)")
                XCTAssertEqual(mesh.edgesWoundAlike, 0, "\(landmark.id)\(suffix): triangles wound against their neighbours")
            }
        }
    }

    /// Decision 1084: the 18 street vehicles and scenery props moved from
    /// `.m3dmodel` to palette-indexed Swift meshes keep the same winding
    /// and outward-facing checks.
    func testEveryConvertedStreetMeshIsDrawnTheRightWayOut() {
        let streetMeshes: [(name: String, model: Map3DModelPack.Model, expectedTriangles: Int)] =
            [
                ("tw-sedan", Map3DTaiwanCars.model(.car), 986),
                ("tw-suv", Map3DTaiwanCars.model(.suv), 1094),
                ("tw-taxi", Map3DTaiwanCars.model(.yellowTaxi), 1026),
                ("tw-van", Map3DTaiwanCars.model(.van), 1036),
                ("hk-double-decker", Map3DHongKongVehicles.rawMesh(.doubleDecker), 2488),
                ("hk-minibus", Map3DHongKongVehicles.rawMesh(.minibus), 2224),
                ("hk-taxi", Map3DHongKongVehicles.rawMesh(.taxi), 2076),
                ("garbage-truck", Map3DGarbageTruck.rawMesh(.garbageTruck), 796),
                ("recycling-truck", Map3DGarbageTruck.rawMesh(.recyclingTruck), 1148),
                ("kenney-pine-tall", Map3DSceneryProp.pineTall.rawMesh(), 136),
                ("kenney-pine", Map3DSceneryProp.pine.rawMesh(), 88),
                ("kenney-pine-young", Map3DSceneryProp.pineYoung.rawMesh(), 64),
                ("kenney-bushes", Map3DSceneryProp.bushes.rawMesh(), 120),
                ("kenney-bushes-large", Map3DSceneryProp.bushesLarge.rawMesh(), 180),
                ("kenney-tank", Map3DSceneryProp.tank.rawMesh(), 332),
                ("coal-bunker", Map3DSceneryProp.coalBunker.rawMesh(), 600),
                ("tw-post-boxes", Map3DSceneryProp.postBoxes.rawMesh(), 352),
                ("tw-bus-stop-pole", Map3DSceneryProp.busStopPole.rawMesh(), 248),
            ]
        for entry in streetMeshes {
            let mesh = Mesh(entry.model)
            XCTAssertEqual(mesh.triangles.count, entry.expectedTriangles, "\(entry.name): triangle count")
            XCTAssertEqual(mesh.edgesWoundAlike, 0, "\(entry.name): triangles wound against their neighbours")
            XCTAssertGreaterThan(mesh.signedVolume, -0.001, "\(entry.name): inside out")
        }
    }

    /// The trucks' bodies have no holes the night shows through: the rims
    /// of their open edges come to less than their length (Meshy's own
    /// models had 31 m of them on the garbage truck, round holes in the
    /// cab and the box, and 37 m on the recycling truck, along its bed and
    /// in its cab's side).
    func testTheTrucksAreClosed() {
        for model in [Map3DStreetModel.garbageTruck, .recyclingTruck] {
            let mesh = Mesh(Map3DGarbageTruck.rawMesh(model))
            let xs = mesh.triangles.joined().map(\.x)
            XCTAssertLessThan(mesh.openEdges, xs.max()! - xs.min()!, "\(model)")
        }
    }

    /// The checks find what they are for: a triangle turned round, and a
    /// model turned inside out.
    func testTheChecksFindTurnedTriangles() {
        let mesh = Mesh(Map3DGarbageTruck.rawMesh(.garbageTruck))
        var one = mesh.triangles
        one[0] = [one[0][0], one[0][2], one[0][1]]
        XCTAssertGreaterThan(Mesh(fileTriangles: one.count, triangles: one).edgesWoundAlike, 0)
        let inside = mesh.triangles.map { [$0[0], $0[2], $0[1]] }
        XCTAssertLessThan(Mesh(fileTriangles: inside.count, triangles: inside).signedVolume, -1)
    }
}

extension Map3DBundledModelFilesTests.Mesh {
    init(fileTriangles: Int, triangles: [[Map3DPoint]]) {
        self.fileTriangles = fileTriangles
        self.triangles = triangles
    }

    init(_ model: Map3DModelPack.Model) {
        fileTriangles = model.triangleCount
        triangles = stride(from: 0, to: model.vertices.count, by: 3).map { start in
            (0..<3).map { model.vertices[start + $0].position }
        }
    }
}
