import Foundation
@testable import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

/// Decision 1899: Taipei 101's studio model in place of decision 370's,
/// close by and far off, lit after dark as decision 370 lit it, and where
/// it stands on the map.
@MainActor
final class Map3DTaipei101Tests: XCTestCase {
    private typealias Bounds = (x: ClosedRange<Float>, y: ClosedRange<Float>, z: ClosedRange<Float>)

    private func bounds(_ vertices: [Map3DVertex]) throws -> Bounds {
        func range(_ values: [Float]) throws -> ClosedRange<Float> { try XCTUnwrap(values.min())...XCTUnwrap(values.max()) }
        return (try range(vertices.map(\.x)), try range(vertices.map(\.y)), try range(vertices.map(\.z)))
    }

    /// Every face the studio's: as many, the size it was accepted at close
    /// by and far off, in the palette; ``Map3DTaipei101`` moves no point,
    /// normal or colour of the mesh the tool wrote.
    func testItIsTheStudios() throws {
        for (full, name, faces) in [(true, "tw-landmark-taipei-101", 6_000), (false, "tw-landmark-taipei-101-far", 2_498)] {
            let data = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(Map3DTaipei101.encoded[name]), options: .ignoreUnknownCharacters))
            let studio = try XCTUnwrap(LandmarkMesh.decodedLandmark(Array(data), full: full, palette: Map3DTaipei101.palette,
                                                                    glass: Map3DTaipei101.glass))
            let model = Map3DTaipeiLandmark.taipei101.model(full: full)
            XCTAssertEqual(model.indices.count / 3, faces)
            XCTAssertEqual(model.indices, studio.indices)
            XCTAssertEqual(model.vertices.count, studio.vertices.count)
            for (a, b) in zip(model.vertices, studio.vertices) {
                XCTAssertEqual([a.x, a.y, a.z, a.nx, a.ny, a.nz], [b.x, b.y, b.z, b.nx, b.ny, b.nz])
                XCTAssertEqual(a.color, b.color)
            }
            let size = try bounds(model.vertices)
            for (range, low, high) in [(size.x, Float(-70.20), Float(68.24)), (size.y, -73.33, 72.95), (size.z, 0, 508)] {
                XCTAssertEqual(range.lowerBound, low, accuracy: 0.011, name)
                XCTAssertEqual(range.upperBound, high, accuracy: 0.011, name)
            }
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(Map3DTaipei101.palette), name)
        }
    }

    /// After dark: the tower's ten sections of glass glow up to their own
    /// tops, their lips and corner strips are floodlit and the spire's tip
    /// is a light; the mall's panes are curtain glass, and the rest plain.
    func testItsLightsAfterDark() throws {
        for full in [true, false] {
            let vertices = Map3DTaipeiLandmark.taipei101.model(full: full).vertices
            let tower = vertices.filter { $0.layer == Map3DVertex.towerGlass }
            XCTAssertEqual(Set(tower.map(\.color)), [Map3DPalette.patinaGreen])
            // Four faces of two triangles a section.
            XCTAssertEqual(tower.count / 3, 10 * 8, "\(full)")
            XCTAssertEqual(Set(tower.map { (($0.z - $0.v) * 10).rounded() / 10 }),
                           [114.8, 153.7, 187.3, 220.9, 254.5, 288.1, 321.7, 355.3, 388.9, 438], "each section's top")
            XCTAssertEqual(tower.map(\.v).max() ?? 1, 0, accuracy: 0.001)
            let floodlit = vertices.filter { $0.layer == Map3DVertex.floodlit }
            XCTAssertEqual(Set(floodlit.map(\.color)), [Map3DPalette.tileWhite])
            XCTAssertGreaterThan(try XCTUnwrap(floodlit.map(\.z).min()), 121)
            let tip = vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tip.isEmpty)
            XCTAssertGreaterThan(try XCTUnwrap(tip.map(\.z).min()), 506)
            XCTAssertEqual(Set(vertices.filter { $0.layer == Map3DVertex.curtainGlass }.map(\.color)), [Map3DPalette.paneSky])
        }
    }

    /// Where it stands: not turned, its spire on OpenStreetMap's (way
    /// 615183623, 25.7 m east and 30.8 m south of its middle), the mall
    /// north and west of the tower; its foot on the ground, its base down
    /// to the lowest ground under it.
    func testItStandsWhereOSMHasIt() throws {
        let landmark = Map3DTaipeiLandmark.taipei101
        XCTAssertEqual(landmark.rotation, 0)
        for full in [true, false] {
            let placed = landmark.model(full: full).placed(origin: .zero, ground: 0, rotation: landmark.rotation)
            let spire = placed.vertices.filter { $0.y > 480 }
            XCTAssertEqual(spire.map(\.x).reduce(0, +) / Float(spire.count), 25.7, accuracy: 0.3)
            XCTAssertEqual(spire.map(\.z).reduce(0, +) / Float(spire.count), 30.8, accuracy: 0.3, "+z is south")
        }
        var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                       longitude: landmark.longitude, half: 300)
        let footing = builder.taipeiFooting(landmark, centre: .zero)
        let base = try XCTUnwrap(footing.bases.first)
        XCTAssertEqual(base.colour, Map3DPalette.arcade, "the band round its foot, carried down")
        let heights = LandmarkMesh.plinthSamples(base.ring, step: 1).map { builder.drawnGround(x: $0.x, z: -$0.y) }
        let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
        XCTAssertEqual(footing.ground, high, accuracy: 0.05, "on the highest ground under it")
        XCTAssertLessThan(footing.ground + base.bottom, low, "its base reaches the ground")
        print("TAIPEI101 ground \(low) to \(high) m, stands at \(footing.ground) m, its base down to \(footing.ground + base.bottom) m")
    }
}
