import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// FUKUOKA-LANDMARKS (decision 854's later note): Fukuoka's landmarks on
/// its 3D map, registered landmarks since decision 895.
final class Map3DFukuokaLandmarksTests: XCTestCase {
    /// Fukuoka Tower stands at Momochihama, its mast as high as the real
    /// one's; Fukuoka Dome beside it and Hakata Station over the subway's
    /// Hakata station (in its tunnel, so the building is not left out),
    /// each as high as the real one, alone in a scene round it.
    func testOnFukuokasMap() throws {
        let world = GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        for (landmark, reach, height) in [(Map3DFukuokaTower.registration, 800.0, Float(234)),
                                          (Map3DFukuokaDome.registration, 400, 84.25),
                                          (Map3DHakataStation.registration, 400, 61)] {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let metre = Double(WorldCoordinate.unitsPerMetre), reach = reach * metre
            let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
            var builder = Map3DScene.Builder(originX: place.x, originY: place.y, region: region, world: world, heights: nil)
            XCTAssertEqual(builder.addHongKongLandmarks(frame: frame), [landmark.id])
            let top = builder.nearMeshes.values.flatMap(\.vertices).map(\.y).max() ?? 0
            XCTAssertEqual(top, height, accuracy: 1, landmark.id)
            XCTAssertTrue(builder.underLandmark(builder.point(x: place.x, y: place.y, height: 0)), landmark.id)
        }
    }

    /// FUKUOKA-TOWER-GLASS: Fukuoka Tower's mirror glass is banded by
    /// its floors, not by mullions: its walls are floor-lined glass (lit
    /// at night as curtain glass is), and none of it curtain glass; the
    /// studio's model (decision 1902) has it in five panes' colours, the
    /// far one's blended slots among them. Hakata
    /// Station's curtain glass (decision 2179) is its upright panes alone,
    /// and so is the dome's (decision 2247).
    func testTheirGlass() {
        let sky = Map3DPalette.paneSky
        for full in [true, false] {
            let vertices = Map3DFukuokaTower.registration.model(full: full).vertices
            let banded = vertices.filter { $0.layer == Map3DVertex.floorLines }
            XCTAssertGreaterThan(banded.count, 0)
            XCTAssertTrue(banded.allSatisfy { abs($0.nz) < 0.7 }, "only walls")
            let panes = Set(Map3DFukuokaTower.registration.bandedGlass.map { Map3DFukuokaTower.registration.palette[$0] })
            XCTAssertTrue(Set(banded.map(\.color)).isSubset(of: panes))
            XCTAssertTrue(banded.contains { $0.color == sky })
            XCTAssertTrue(banded.contains { $0.v > 100 }, "v is the height in metres")
            XCTAssertFalse(vertices.contains { $0.layer == Map3DVertex.curtainGlass })
        }
        for full in [true, false] {
            let station = Map3DHakataStation.registration.model(full: full).vertices
            let panes = station.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == sky && abs($0.nz) < 0.02 })
        }
        for full in [true, false] {
            let panes = Map3DFukuokaDome.registration.model(full: full).vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == sky && abs($0.nz) < 0.7 })
        }
    }
}
