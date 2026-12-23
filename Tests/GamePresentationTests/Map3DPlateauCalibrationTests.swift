import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1411: the landmarks of Japan's maps that were modelled from
/// photographs and OpenStreetMap where PLATEAU has only LOD1 boxes, laid
/// over PLATEAU's outlines (`tools/jp-plateau/audit_lod1_footprints.py`):
/// ``Map3DMunakataTaisha`` and ``Map3DMunakataTaishaGrove`` stand where
/// PLATEAU's outline of the halls does, and ``Map3DFukuokaTower``'s
/// triangle is as wide as the surveyed one.
final class Map3DPlateauCalibrationTests: XCTestCase {
    /// Metres east and north from one place to another near Munakata
    /// (GRS80 at 33.83°).
    func metres(fromLatitude a: Double, longitude b: Double, toLatitude c: Double, longitude d: Double) -> (east: Double, north: Double) {
        ((d - b) * 92_567.18, (c - a) * 110_919.34)
    }

    /// Munakata Taisha's two halls stand on PLATEAU's outline of them
    /// (Munakata 2020, building `bldg_fcf67e25…`, its box's middle at
    /// 33.8311273, 130.5143027): 0.28 m from it, where they stood 2.28 m
    /// north of it, over the cloister round them. The grove keeps its place
    /// round the halls.
    func testMunakatasHallsStandOnPlateausOutline() {
        let halls = Map3DMunakataTaisha.registration, grove = Map3DMunakataTaishaGrove.registration
        let off = metres(fromLatitude: halls.latitude, longitude: halls.longitude, toLatitude: 33.8311273, longitude: 130.5143027)
        XCTAssertLessThan(hypot(off.east, off.north), 0.5)
        let round = metres(fromLatitude: halls.latitude, longitude: halls.longitude, toLatitude: grove.latitude, longitude: grove.longitude)
        XCTAssertEqual(round.east, 4.25, accuracy: 0.05)
        XCTAssertEqual(round.north, -11.30, accuracy: 0.05)
    }

    /// Fukuoka Tower's shaft, near and far, measured by itself between its
    /// foot's hall and its deck (30 to 115 m): the studio's model (decision
    /// 1902) has OpenStreetMap's three walls, 23.48, 23.90 and 24.24 m
    /// (PLATEAU's outline of the foot has 25.2 to 25.8 m). The entrance hall south-east of it is lower than 12 m
    /// and reaches 20.8 m east of the shaft. Its mast still reaches 234 m.
    func testFukuokaTowersTriangleIsAsWideAsTheSurveyedOne() throws {
        for full in [true, false] {
            let vertices = Map3DFukuokaTower.registration.model(full: full).vertices
            // A landmark's model: x east, y north, z up.
            let shaft = vertices.filter { $0.z >= 30 && $0.z <= 115 }
            let xs = shaft.map(\.x), ys = shaft.map(\.y)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), 23.24, accuracy: 0.05, "\(full)")
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), 22.41, accuracy: 0.05, "\(full)")
            let west = try XCTUnwrap(shaft.min { $0.x < $1.x }), south = try XCTUnwrap(shaft.min { $0.y < $1.y })
            let east = try XCTUnwrap(shaft.max { $0.x < $1.x })
            for (one, other, length) in [(east, west, Float(23.48)), (south, east, 23.90), (west, south, 24.24)] {
                XCTAssertEqual(hypot(one.x - other.x, one.y - other.y), length, accuracy: 0.05, "\(full)")
            }
            let hall = vertices.filter { $0.x > (xs.max() ?? 0) + 0.5 }
            XCTAssertFalse(hall.isEmpty)
            XCTAssertLessThan(hall.map(\.z).max() ?? 0, 12, "\(full)")
            XCTAssertEqual((hall.map(\.x).max() ?? 0) - (xs.max() ?? 0), 20.78, accuracy: 0.05, "\(full)")
            XCTAssertEqual(vertices.map(\.z).max() ?? 0, 234, accuracy: 0.01, "\(full)")
        }
    }
}
