import Foundation
@testable import GamePresentation
import XCTest

/// The studio's Beimen station (1912) and Fenqihu garage of the Alishan
/// Forest Railway (``Map3DBeimenStation``, ``Map3DFenqihuGarage``): the
/// catalog's Beimen draws the station, the second batch's Beimen study
/// (``Map3DStationExteriorBatch2``) stands it on its OpenStreetMap outline
/// in place of the procedural block, its porch to the station square and
/// its canopy to the line, and the garage is a landmark beside Fenqihu
/// station, its doorway to the Chiayi end of the line.
final class Map3DBeimenFenqihuTests: XCTestCase {
    /// It decodes at the studio's triangle counts (nothing lost), on the
    /// ground, at the brief's size (16.5 × 9.8 × 6.2 m), its canopy short
    /// of the platform line, in palette colours only; and it is the
    /// catalog's Beimen, of the forest railway.
    func testTheStationDecodesAndIsTheCatalogsBeimen() throws {
        let entry = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.beimen.rawValue })
        XCTAssertEqual(entry.name, "北門")
        XCTAssertEqual(entry.system, "afr_sched")
        XCTAssertEqual(entry.profile, .timber)
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )
        for colour in Map3DBeimenStation.meshPalette { XCTAssertTrue(paletteHexes.contains(colour)) }
        let near = try XCTUnwrap(Map3DStudioStation.beimen.model(far: false))
        let far = try XCTUnwrap(Map3DStudioStation.beimen.model(far: true))
        XCTAssertEqual(near.triangleCount, 1772)
        XCTAssertEqual(far.triangleCount, 484)
        for model in [near, far] {
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, model.name)
            XCTAssertEqual(model.minimum.x, -8.25, accuracy: 0.05, model.name)
            XCTAssertEqual(model.maximum.x, 8.25, accuracy: 0.05, model.name)
            XCTAssertEqual(model.minimum.y, -5.0, accuracy: 0.05, model.name)
            XCTAssertEqual(model.maximum.y, 4.8, accuracy: 0.05, model.name)
            XCTAssertEqual(model.maximum.z, 6.2, accuracy: 0.05, model.name)
            XCTAssertLessThanOrEqual(model.maximum.y, Map3DStudioStation.platformLine, model.name)
            XCTAssertTrue(model.vertices.allSatisfy { Map3DBeimenStation.meshPalette.contains($0.color) }, model.name)
        }
        // The far model leaves out the pale frames only.
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DPalette.cityOfficeWalls[4] })
        XCTAssertFalse(far.vertices.contains { $0.color == Map3DPalette.cityOfficeWalls[4] })
    }

    /// The second batch's Beimen study is the studio's model and the
    /// outline, none of the procedural block's colours left; it stands on
    /// its outline, its porch (the model's −y, 5.0 m from its middle) to
    /// the station square in the south-south-east, its canopy (+y, 4.8 m)
    /// to the line in the north-north-west, its panes lit after dark.
    func testTheStudyStandsOnItsOutlineFacingTheSquare() throws {
        let retired: [UInt32] = [0x526B5B, 0x363D39, 0xF0F0E5, 0xA9C3BD, 0x505A52, 0x222B27, 0x405446].map(Map3DColor.rgb)
        let origin = Map3DPoint(28.842, 0, -0.829)
        // Towards 157.73°, east and north.
        let front = Map3DPoint(sinf(157.73 * .pi / 180), 0, cosf(157.73 * .pi / 180))
        let outline = Map3DStationExteriorBatch2.way353120128.map { Map3DPoint($0.0, 0, $0.1) }
        for detail in [Map3DStationExteriorBatch2.LevelOfDetail.near, .far] {
            let own = try XCTUnwrap(Map3DStudioStation.beimen.model(far: detail == .far))
            let study = Map3DStationExteriorBatch2.mesh(for: .beimen, detail: detail)
            let label = "\(detail)"
            for colour in retired { XCTAssertFalse(study.vertices.contains { $0.color == colour }, label) }
            XCTAssertEqual(study.triangleCount, own.triangleCount + 2 * outline.count, label)
            let body = study.vertices.filter { Map3DBeimenStation.meshPalette.contains($0.color) }
            let along = body.map { Map3DPoint($0.x - origin.x, 0, $0.z - origin.z).dot(front) }
            XCTAssertEqual(along.max()!, 5.0, accuracy: 0.05, label)
            XCTAssertEqual(-along.min()!, 4.8, accuracy: 0.05, label)
            XCTAssertTrue(body.contains { $0.layer == Map3DVertex.glowing && $0.color == Map3DPalette.paneSky }, label)
            // Its foot inside (or within 3 m of) the outline.
            for vertex in body where vertex.y < 0.5 {
                let distance = Map3DStationExterior.distance(from: Map3DPoint(vertex.x, 0, vertex.z), to: outline)
                XCTAssertLessThan(distance, 3, "\(label) (\(vertex.x), \(vertex.z))")
            }
        }
        // The square's middle (OSM way 791966504) is on its porch's side.
        let square = Map3DPoint(43.9, 0, -19.4) - origin
        XCTAssertGreaterThan(square.dot(front), 15)
    }

    /// The rail clearance cut leaves the station whole.
    func testTheTrackLeavesItWhole() {
        func standing(_ vertices: [Map3DVertex], up: (Map3DVertex) -> Float) -> Int {
            stride(from: 0, to: vertices.count, by: 3).filter { start in
                vertices[start..<(start + 3)].contains { up($0) > 0.5 }
            }.count
        }
        for detail in [Map3DStationExteriorBatch2.LevelOfDetail.near, .far] {
            let whole = Map3DStationExteriorBatch2.mesh(for: .beimen, detail: detail)
            let cut = Map3DStationExteriorBatch2.model(for: .beimen, detail: detail)
            let wholeTriangles = whole.indices.map { whole.vertices[Int($0)] }
            XCTAssertEqual(standing(cut.vertices, up: \.z), standing(wholeTriangles, up: \.y), "\(detail)")
        }
    }

    /// The garage is a registered landmark of Taiwan's map with every
    /// triangle of the studio's (2,788 near, 528 far), its middle on OSM
    /// way 444356451's; its long side along that way, 49.6° east of
    /// north, its doorway's dark back (and, from afar, its vents') at the
    /// south-west end, towards the Chiayi end of the line.
    func testTheGarageStandsBesideFenqihu() throws {
        let garage = try XCTUnwrap(Map3DLandmarkRegistry.registration("tw-fenqihu-garage"))
        XCTAssertEqual(garage.map, "taiwan")
        let near = garage.model(full: true), far = garage.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 2788)
        XCTAssertEqual(far.indices.count / 3, 528)
        // Its middle 63.8 m east and 42.2 m north of the study's Fenqihu
        // origin (23.50534 N, 120.69492 E).
        let (longitude, latitude) = Map3DStationExteriorBatch2.fenqihuOrigin
        let east = (garage.longitude - longitude) * .pi / 180 * 6_378_137 * cos(latitude * .pi / 180)
        let north = (garage.latitude - latitude) * .pi / 180 * 6_378_137
        XCTAssertEqual(east, 63.81, accuracy: 0.5)
        XCTAssertEqual(north, 42.19, accuracy: 0.5)
        // The dark doorway back and vents, mean bearing from its middle.
        for model in [near, far] {
            let dark = model.vertices.filter { $0.color == Map3DPalette.mtrCharcoal }
            XCTAssertFalse(dark.isEmpty)
            let x = dark.map(\.x).reduce(0, +) / Float(dark.count), y = dark.map(\.y).reduce(0, +) / Float(dark.count)
            var bearing = atan2f(x, y) * 180 / .pi
            if bearing < 0 { bearing += 360 }
            XCTAssertEqual(bearing, 229.6, accuracy: 20, "full \(model.full)")
        }
        // Its body is the turned 43 × 17.5 m rectangle.
        let body = try XCTUnwrap(garage.body)
        func length(_ a: (x: Float, y: Float), _ b: (x: Float, y: Float)) -> Float { hypotf(b.x - a.x, b.y - a.y) }
        XCTAssertEqual(length(body[0], body[1]), 43, accuracy: 0.05)
        XCTAssertEqual(length(body[1], body[2]), 17.5, accuracy: 0.05)
    }
}
