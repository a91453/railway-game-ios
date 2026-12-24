import Foundation
@testable import GamePresentation
import XCTest

/// Scenic freight wagons (`FUSE-WORK-TRAINS`): deep-blue tank car, rust
/// boxcar and dark-grey timber gondola, near and far, wired into the
/// `FREIGHTMIXED` train set behind the R200.
final class Map3DScenicFreightWagonsTests: XCTestCase {
    func testTheThreeScenicWagonsDecodeWithExpectedBoundsTrianglesAndPalette() {
        let specs: [(kind: Map3DScenicFreightWagons.Kind, prefix: String,
                     length: Float, width: Float, height: Float,
                     nearTris: Int, farTris: Int, signatureColour: UInt32)] = [
            (.tank, "freight-tank-car", 13.60, 2.68, 3.88, 1_720, 816, Map3DContainerWagon.blue),
            (.boxcar, "freight-boxcar", 11.80, 2.82, 3.78, 1_360, 628, Map3DContainerWagon.rust),
            (.gondola, "freight-gondola", 13.20, 2.82, 2.68, 1_424, 696, Map3DPalette.timber),
        ]

        let allowedColours = Set(Map3DScenicFreightWagons.meshPalette)
        for spec in specs {
            let near = Map3DScenicFreightWagons.model(spec.kind, far: false)
            let far = Map3DScenicFreightWagons.model(spec.kind, far: true)
            XCTAssertEqual(near.triangleCount, spec.nearTris, "\(spec.kind) near triangles")
            XCTAssertEqual(far.triangleCount, spec.farTris, "\(spec.kind) far triangles")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(spec.kind): far under half of near")

            for model in [near, far] {
                XCTAssertTrue(model.name.hasPrefix(spec.prefix), "\(model.name): decoded studio mesh, not fallback")
                XCTAssertEqual(model.length, spec.length, accuracy: 0.02, "\(model.name) length")
                XCTAssertEqual(model.maximum.y - model.minimum.y, spec.width, accuracy: 0.02, "\(model.name) width")
                XCTAssertEqual(model.maximum.z, spec.height, accuracy: 0.02, "\(model.name) height")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, "\(model.name) stands on rail")
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: allowedColours), "\(model.name) palette")
                XCTAssertTrue(model.vertices.allSatisfy { !$0.glows }, "\(model.name): no glowing faces")
                XCTAssertEqual(Set(model.vertices.map(\.color).filter(Map3DTrainLights.isGlass)), [], "\(model.name): no glass")
                XCTAssertFalse(Map3DTrainMaterial.marksOwnGlass(model), "\(model.name)")
                XCTAssertNil(Map3DTrainLights.windowModel(of: model), "\(model.name)")
            }

            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))),
                          "\(spec.kind): far colours subset of near")
            XCTAssertTrue(near.vertices.contains { $0.color == spec.signatureColour },
                          "\(spec.kind): carries its signature palette colour")
        }

        // Gondola is lower than both tank car and boxcar by more than 1 m.
        let tank = Map3DScenicFreightWagons.model(.tank)
        let boxcar = Map3DScenicFreightWagons.model(.boxcar)
        let gondola = Map3DScenicFreightWagons.model(.gondola)
        XCTAssertLessThan(gondola.maximum.z + 1.0, tank.maximum.z)
        XCTAssertLessThan(gondola.maximum.z + 1.0, boxcar.maximum.z)
    }

    func testMixedScenicFreightTrainSetCyclesAllThreeWagonsBehindR200() throws {
        let pack = Map3DModelPack.standard
        let key = Map3DFreightWagons.mixedKey
        let layout = try XCTUnwrap(pack.layout(forType: key, count: 8))
        let names = layout.map { pack.models[$0.model].name }
        XCTAssertEqual(names, [
            "set-R200CK-head",
            "set-FREIGHTMIXED-car",
            "set-FREIGHTMIXED-centre",
            "set-FREIGHTMIXED-fourth",
            "set-FREIGHTMIXED-car",
            "set-FREIGHTMIXED-centre",
            "set-FREIGHTMIXED-fourth",
            "set-FREIGHTMIXED-tail",
        ])
        XCTAssertNotNil(Map3DShowcase.entry(key))
        XCTAssertEqual(Map3DShowcase.entry(key)?.category, .taiwanRailway)
    }
}
