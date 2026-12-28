import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2357: the skyline's landmarks on the real maps' ground. One the
/// layer draws from afar stands where its chunk stands it from near, so
/// nothing moves as one takes over from the other; and `Beacon.floor`, which
/// Android goes by past its land, is that ground.
final class Map3DSkylineBeaconsGroundTests: XCTestCase {
    typealias Beacons = Map3DSkylineBeacons

    func testEachStandsAsItsChunkStandsIt() throws {
        for beacon in Beacons.catalog where beacon.map == "taiwan" || Map3DPlacementAuditLandmarksTests.overseas[beacon.map] != nil {
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: beacon.map, latitude: beacon.latitude,
                                                                                longitude: beacon.longitude, half: 400)
            let place = frame.worldPosition(latitude: beacon.latitude, longitude: beacon.longitude)
            let middle = builder.point(x: place.x, y: place.y, height: 0)
            let own = try XCTUnwrap(Beacons.stood(beacon, middle: middle, key: .init(column: 0, row: 0)) { builder.drawnGround(x: $0, z: $1) }, beacon.id)
            // A model's floor is its 0, or its sink over that.
            let sink = Map3DLandmarkRegistry.registration(beacon.id)?.sink ?? 0
            XCTAssertEqual(beacon.floor, own.floor + sink, accuracy: 0.5, beacon.id)

            if beacon.map == "taiwan" { _ = builder.addTaipeiLandmarks(frame: frame) }
            _ = builder.addHongKongLandmarks(frame: frame)
            // Every corner of it is in its chunk, to the bit, with the mark
            // (others of the layer may stand in the same one).
            let marked = Set(builder.farMeshes.values.flatMap(\.vertices).filter { $0.color >> 24 == Beacons.mark }.map(corner))
            XCTAssertTrue(Set(own.mesh.vertices.map(corner)).isSubset(of: marked), beacon.id)
        }
    }

    private func corner(_ v: Map3DVertex) -> SIMD3<Float> { SIMD3(v.x, v.y, v.z) }
}
