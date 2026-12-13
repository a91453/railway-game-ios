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

    /// Fukuoka Tower's body, near and far, is 23.10 m east to west and
    /// 24.98 m north to south: its north face 23.33 m (turned 8°) and its
    /// two southern faces 24.02 m, for OpenStreetMap's surveyed 23.48 to
    /// 24.15 m and the 25.2 to 25.8 m of PLATEAU's outline of its foot;
    /// the earlier version's 20.0 and 20.59 m made it 19.8 m by 21.4 m.
    /// Its mast still reaches 234 m.
    func testFukuokaTowersTriangleIsAsWideAsTheSurveyedOne() {
        for full in [true, false] {
            let vertices = Map3DFukuokaTower.registration.model(full: full).vertices
            // A landmark's model: x east, y north, z up.
            let body = vertices.filter { $0.z <= 150 }
            let xs = body.map(\.x), ys = body.map(\.y)
            XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), 23.10, accuracy: 0.05, "\(full)")
            XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), 24.98, accuracy: 0.05, "\(full)")
            XCTAssertEqual(vertices.map(\.z).max() ?? 0, 234, accuracy: 0.01, "\(full)")
        }
    }
}
