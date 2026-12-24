import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1930: Tokyo Tower, the studio's model as it was passed, its
/// axis where the real one stands. (`Map3DLandmarkRegistryTests` holds its
/// hashes, size and budget.)
@MainActor
final class Map3DTokyoTowerTests: XCTestCase {
    private static let landmark = Map3DTokyoTower.registration

    func testTheModelIsTheStudios() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration("jp-landmark-tokyo-tower")?.map, OverseasMap.tokyo.packFolder)
        for (full, triangles) in [(true, 4_492), (false, 1_800)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            // 332.9 m over its ground, which is 0.25 m over its foot.
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()) - 0.25, 332.9, accuracy: 0.006)
            // Its windows alone are glass, all upright.
            let panes = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertEqual(Set(panes.map(\.color)), [Map3DPalette.paneSky])
            XCTAssertEqual(model.vertices.filter { $0.color == Map3DPalette.paneSky }.count, panes.count)
            XCTAssertTrue(panes.allSatisfy { abs($0.nz) < 0.05 })
        }
    }

    /// The registration's place is the middle of the model's box, which is
    /// not the tower's axis: the axis itself, the middle of its four
    /// piers, stands on the real one's to a centimetre, near and far.
    func testItsAxisStandsWhereTheRealOneDoes() throws {
        let axis = Map3DTokyoTower.axis
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: axis.latitude, longitudeDegrees: axis.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let real = frame.worldPosition(latitude: axis.latitude, longitude: axis.longitude)
        let place = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        for full in [true, false] {
            let feet = Self.landmark.model(full: full).vertices.filter { $0.color == Map3DPalette.portal && $0.z < 0.005 }
            // Four piers of four corners each, one in every quarter.
            let corners = Set(feet.map { SIMD2($0.x, $0.y) })
            XCTAssertEqual(corners.count, 16)
            let middle = corners.reduce(SIMD2<Double>.zero) { $0 + SIMD2(Double($1.x), Double($1.y)) } / Double(corners.count)
            // The world's y runs south.
            let east = (place.x - real.x) / metre + middle.x, north = (real.y - place.y) / metre + middle.y
            XCTAssertLessThanOrEqual(hypot(east, north), 0.01, "\(full): \(east) m east, \(north) m north of the axis")
        }
    }
}
