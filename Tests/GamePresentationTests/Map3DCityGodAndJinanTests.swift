import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1924: the studio's Provincial City God Temple and Jinan
/// Presbyterian Church, as built and as they stand in Taipei.
/// (`Map3DLandmarkRegistryTests` holds their hashes, size and budgets.)
@MainActor
final class Map3DCityGodAndJinanTests: XCTestCase {
    private static let temple = Map3DProvincialCityGodTemple.registration
    private static let church = Map3DJinanChurch.registration

    func testTheModelsAreTheStudios() throws {
        for (landmark, near, far, colours) in [(Self.temple, 2_580, 1_098, 15), (Self.church, 3_158, 1_398, 8)] {
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                XCTAssertEqual(Set(model.vertices.map(\.color)).count, colours, "\(landmark.id) \(full)")
            }
        }
        // The two golden roofs, the gate's and the hall's behind it.
        let gold = Self.temple.model(full: true).vertices.filter { $0.color == Map3DPalette.taipeiTempleRidgeGold }.map(\.z)
        XCTAssertTrue(gold.contains { (4...6.1).contains($0) } && gold.contains { (9...10.9).contains($0) })
    }

    /// The church's windows are glass, lit after dark; its slate roof,
    /// and all else of it, is not. The temple has none.
    func testOnlyTheWindowsAreGlass() {
        for full in [true, false] {
            let church = Self.church.model(full: full).vertices
            let glass = church.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertEqual(glass.count, full ? 660 : 480, "every pane, three corners a triangle")
            XCTAssertTrue(glass.allSatisfy { $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 }, "upright panes only")
            let roof = church.filter { $0.color == Map3DPalette.taipeiTempleRoofSlate }
            XCTAssertFalse(roof.isEmpty)
            XCTAssertTrue(roof.allSatisfy { $0.layer == LandmarkMesh.plain })
            XCTAssertTrue(Self.temple.model(full: full).vertices.allSatisfy { $0.layer == LandmarkMesh.plain })
        }
    }

    /// The ground the map draws is level under both, wherever the game
    /// began (its triangles fall otherwise from another middle): at the
    /// temple's foot, 12 cm under its paving, and at the church's own
    /// ground, 0.25 m over the foot of its foundation. No base is laid.
    func testTheyStandOnLevelGround() throws {
        for landmark in [Self.temple, Self.church] {
            for (north, east) in [(0.0, 0.0), (0.0002, 0.0001), (-0.0001, 0.0003), (0.01, -0.01)] {
                var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north, longitudeDegrees: landmark.longitude + east)))
                try world.mapGround()
                let frame = try XCTUnwrap(RealWorldFrame(world: world))
                let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                let reach = 300 * Double(WorldCoordinate.unitsPerMetre)
                var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                                 region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                                 world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
                let model = landmark.model(full: true)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: .zero, rotation: 0)
                let footing = builder.landmarkFooting(of: model, body: body, centre: .zero, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                let foot = try XCTUnwrap(model.footOutline())
                let ground = LandmarkMesh.plinthSamples(foot.ring, step: 1).map { builder.drawnGround(x: $0.x, z: -$0.y) - footing.ground }
                XCTAssertNil(footing.plinth, landmark.id)
                XCTAssertEqual(try XCTUnwrap(ground.max()), landmark.sink, accuracy: 0.05, landmark.id)
                XCTAssertEqual(try XCTUnwrap(ground.min()), landmark.sink, accuracy: 0.05, landmark.id)
            }
        }
    }

    /// No building the game still draws beside them and no street's
    /// roadway lies under them.
    func testTheyKeepClearOfTheBuildingsAndStreets() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        for landmark in [Self.temple, Self.church] {
            let points = landmark.model(full: true).vertices.map { (x: $0.x, y: $0.y) }
            let footprints = try LandmarkAlignmentDumpTests.footprints(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude)
            let drawn = footprints.map(\.ring).filter { !LandmarkAlignmentDumpTests.leftOut($0, far: landmark.model(full: false), replaces: []) }
            XCTAssertGreaterThan(drawn.count, 10, "\(landmark.id): the buildings round it")
            XCTAssertLessThan(drawn.count, footprints.count, "\(landmark.id): its own outline is not drawn again")
            for ring in drawn {
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(landmark.id): in the building \(ring)")
            }
            let (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 150)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 60 else { continue }
                    streets += 1
                    let least = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                    XCTAssertGreaterThan(least, half, "\(landmark.id): on a \(road.kind) road")
                }
            }
            XCTAssertGreaterThan(streets, 0, "\(landmark.id): the streets round it")
        }
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [[Float]]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a[1] > y) != (b[1] > y) {
            if x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0] { odd.toggle() }
        }
        return odd
    }
}
