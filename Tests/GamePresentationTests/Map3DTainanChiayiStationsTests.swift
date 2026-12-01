import Foundation
@testable import GamePresentation
import XCTest

/// The studio's Tainan (1936) and Chiayi (1933) stations
/// (``Map3DTainanStation``, ``Map3DChiayiStation``): their catalog stations
/// draw them, and the second batch's studies (``Map3DStationExteriorBatch2``)
/// stand them on their OpenStreetMap outlines, facing their station squares,
/// in place of the procedural blocks.
final class Map3DTainanChiayiStationsTests: XCTestCase {
    private func catalogStation(_ id: String) throws -> Map3DStationKit.Station {
        try XCTUnwrap(Map3DStationKit.stations.first { $0.id == id })
    }

    /// Both decode at the studio's triangle counts (nothing lost), on the
    /// ground, at the brief's size, their platform side within y 6, in
    /// palette colours only; and they are the catalog's Tainan and Chiayi.
    func testTheModelsDecodeAndAreTheCatalogsStations() throws {
        let specs: [(station: Map3DStudioStation, name: String, profile: Map3DStationKit.Profile,
                     near: Int, far: Int, x: ClosedRange<Float>, y: ClosedRange<Float>, height: Float)] = [
            (.tainan, "臺南", .tainan, 3528, 1492, -25.5...25.5, -22.5...4.5, 14.2),
            (.chiayi, "嘉義", .chiayi, 3584, 1488, -32.35...32.35, -18.2...4.5, 14.0),
        ]
        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )
        for spec in specs {
            let entry = try catalogStation(spec.station.rawValue)
            XCTAssertEqual(entry.name, spec.name)
            XCTAssertEqual(entry.system, "tra_sched")
            XCTAssertEqual(entry.profile, spec.profile)
            for colour in spec.station.meshPalette { XCTAssertTrue(paletteHexes.contains(colour), spec.station.name) }
            let near = try XCTUnwrap(spec.station.model(far: false)), far = try XCTUnwrap(spec.station.model(far: true))
            XCTAssertEqual(near.triangleCount, spec.near, spec.station.name)
            XCTAssertEqual(far.triangleCount, spec.far, spec.station.name)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, spec.station.name)
            for model in [near, far] {
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, model.name)
                XCTAssertEqual(model.minimum.x, spec.x.lowerBound, accuracy: 0.05, model.name)
                XCTAssertEqual(model.maximum.x, spec.x.upperBound, accuracy: 0.05, model.name)
                XCTAssertEqual(model.minimum.y, spec.y.lowerBound, accuracy: 0.05, model.name)
                XCTAssertEqual(model.maximum.y, spec.y.upperBound, accuracy: 0.05, model.name)
                XCTAssertLessThanOrEqual(model.maximum.y, Map3DStudioStation.platformLine, model.name)
                XCTAssertEqual(model.maximum.z, spec.height, accuracy: 0.05, model.name)
                XCTAssertTrue(model.vertices.allSatisfy { spec.station.meshPalette.contains($0.color) }, model.name)
            }
        }
    }

    /// The second batch's Tainan and Chiayi studies are the studio's model
    /// and the outlines, none of the procedural blocks' colours left; each
    /// stands on its outline with its long side along it and its front to
    /// its station square: Tainan's clock (the front's only `tileWhite`)
    /// west of its middle, Chiayi's entrance canopy (its only
    /// `slateRoofTile`) south-east of its middle.
    func testTheStudiesStandOnTheirOutlinesFacingTheirSquares() throws {
        let retired: [UInt32] = [0xEDE5D2, 0xC9922E, 0xB58D53, 0x9EBCBA, 0x9DB8B9, 0xF4F2E8, 0xD8D2C6, 0x777B78,
                                 0xFFFDF7, 0xE5E1D9, 0xD7C3B9, 0x9FB5B6, 0x717A78].map(Map3DColor.rgb)
        // Compass bearing (degrees east of north) from `a` to `b` in the
        // study's metres (x east, z north).
        func bearing(_ a: Map3DPoint, _ b: Map3DPoint) -> Float {
            var degrees = atan2f(b.x - a.x, b.z - a.z) * 180 / .pi
            if degrees < 0 { degrees += 360 }
            return degrees
        }
        func centre(_ vertices: [Map3DVertex]) -> Map3DPoint {
            vertices.reduce(Map3DPoint.zero) { $0 + Map3DPoint($1.x, $1.y, $1.z) } * (1 / Float(max(vertices.count, 1)))
        }
        let cases: [(study: Map3DStationExteriorBatch2.Station, own: Map3DStudioStation, mark: UInt32,
                     origin: Map3DPoint, front: Float, outline: [(Float, Float)])] = [
            (.tainan, .tainan, Map3DPalette.tileWhite, Map3DPoint(-73.892, 0, 1.228), 279.73,
             Map3DStationExteriorBatch2.relation6477070),
            (.chiayi, .chiayi, Map3DPalette.slateRoofTile, Map3DPoint(-44.127, 0, -81.551), 130.32,
             Map3DStationExteriorBatch2.way286891391),
        ]
        for spec in cases {
            for detail in [Map3DStationExteriorBatch2.LevelOfDetail.near, .far] {
                let own = try XCTUnwrap(spec.own.model(far: detail == .far))
                let study = Map3DStationExteriorBatch2.mesh(for: spec.study, detail: detail)
                let label = "\(spec.study) \(detail)"
                for colour in retired { XCTAssertFalse(study.vertices.contains { $0.color == colour }, label) }
                let body = study.vertices.filter { spec.own.meshPalette.contains($0.color) && $0.y > 0.01 }
                XCTAssertGreaterThanOrEqual(study.triangleCount, own.triangleCount, label)
                // Its middle where it was put, its front the way the real one faces.
                let mark = study.vertices.filter { $0.color == spec.mark }
                XCTAssertFalse(mark.isEmpty, label)
                XCTAssertEqual(bearing(spec.origin, centre(mark)), spec.front, accuracy: 6, label)
                // Its ground floor inside (or within 3.5 m of) the outline.
                let outline = spec.outline.map { Map3DPoint($0.0, 0, $0.1) }
                for vertex in body where vertex.y < 0.5 {
                    let distance = Map3DStationExterior.distance(from: Map3DPoint(vertex.x, 0, vertex.z), to: outline)
                    XCTAssertLessThan(distance, 3.5, "\(label) (\(vertex.x), \(vertex.z))")
                }
            }
        }
    }

    /// The scene's rail clearance cut leaves the stations whole (Chiayi's
    /// outline on the ground, which reaches platform 1, it may cut).
    func testTheTrackLeavesThemWhole() {
        // Triangles reaching over half a metre (the outline lies lower);
        // `up` the height of a vertex (the study's y, the model's z).
        func standing(_ vertices: [Map3DVertex], up: (Map3DVertex) -> Float) -> Int {
            stride(from: 0, to: vertices.count, by: 3).filter { start in
                vertices[start..<(start + 3)].contains { up($0) > 0.5 }
            }.count
        }
        for station: Map3DStationExteriorBatch2.Station in [.tainan, .chiayi] {
            for detail in [Map3DStationExteriorBatch2.LevelOfDetail.near, .far] {
                let whole = Map3DStationExteriorBatch2.mesh(for: station, detail: detail)
                let cut = Map3DStationExteriorBatch2.model(for: station, detail: detail)
                let wholeTriangles = whole.indices.map { whole.vertices[Int($0)] }
                XCTAssertEqual(standing(cut.vertices, up: \.z), standing(wholeTriangles, up: \.y), "\(station) \(detail)")
            }
        }
    }
}
