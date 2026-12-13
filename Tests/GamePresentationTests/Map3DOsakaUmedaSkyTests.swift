@testable import GamePresentation
import XCTest

final class Map3DOsakaUmedaSkyTests: XCTestCase {
    func testRegistrationAndMeshes() throws {
        let landmark = try XCTUnwrap(Map3DLandmarkRegistry.registration("kansai-umeda-sky"))
        XCTAssertEqual(landmark.map, "kansai")
        XCTAssertEqual(landmark.latitude, 34.705295)
        XCTAssertEqual(landmark.longitude, 135.4901388)
        XCTAssertEqual(landmark.sink, 1.5)
        XCTAssertNil(landmark.plinth)
        XCTAssertEqual(landmark.size.x, 112.30, accuracy: 0.01)
        XCTAssertEqual(landmark.size.y, 61.86, accuracy: 0.01)
        XCTAssertEqual(landmark.size.z - landmark.sink, 173, accuracy: 0.01)

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count, 2_952 * 3)
        XCTAssertEqual(far.indices.count, 980 * 3)
        XCTAssertLessThanOrEqual(far.indices.count * 2, near.indices.count)
        let palette = [
            Map3DPalette.trimBlue, Map3DPalette.nagasakiAqua, Map3DPalette.concreteWalls[0],
            Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.r100BreezyRoof,
            Map3DPalette.slateRoofTile, Map3DPalette.r100BreezyNavy, Map3DPalette.stone,
        ]
        XCTAssertEqual(landmark.palette, palette)
        let colours = Set(palette)
        XCTAssertEqual(colours.count, 9)
        for mesh in [near, far] {
            XCTAssertEqual(Set(mesh.vertices.map(\.color)), colours)
            let xs = mesh.vertices.map(\.x), ys = mesh.vertices.map(\.y), zs = mesh.vertices.map(\.z)
            let west = try XCTUnwrap(xs.min()), east = try XCTUnwrap(xs.max())
            let south = try XCTUnwrap(ys.min()), north = try XCTUnwrap(ys.max())
            XCTAssertEqual((west + east) / 2, 0, accuracy: 0.01)
            XCTAssertEqual((south + north) / 2, 0, accuracy: 0.01)
            XCTAssertEqual(east - west, landmark.size.x, accuracy: 0.01)
            XCTAssertEqual(north - south, landmark.size.y, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(zs.max()), landmark.size.z, accuracy: 0.01)

            // Reversing the turn preserves the spans but puts the westernmost
            // footing corner north of the centre, against the neighbours.
            let foot = mesh.vertices.filter { $0.z == 0 && $0.color == Map3DPalette.stone }
            let corner = try XCTUnwrap(foot.min { $0.x < $1.x })
            XCTAssertEqual(corner.x, -56.14, accuracy: 0.01)
            XCTAssertEqual(corner.y, -23.82, accuracy: 0.01)
        }
    }
}
