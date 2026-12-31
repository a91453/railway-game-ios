import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1922: Taipei Arena and the Hayashi Department Store, the
/// studio's models: as they were passed, where the real ones stand, on the
/// ground, clear of the roads, with the real building each is made from not
/// drawn again in it. (`Map3DLandmarkRegistryTests` holds their hashes,
/// sizes and budgets.)
final class Map3DTaipeiArenaTests: XCTestCase {
    private static let arena = Map3DTaipeiArena.registration
    private static let hayashi = Map3DHayashiDepartmentStore.registration
    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    func testTheModelsAreTheStudios() throws {
        for (landmark, near, far) in [(Self.arena, 3_808, 1_894), (Self.hayashi, 2_990, 1_290)] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), landmark.size.z, accuracy: 0.011, landmark.id)
                // Its windows are glass, all upright.
                let glass = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
                XCTAssertFalse(glass.isEmpty, landmark.id)
                XCTAssertTrue(glass.allSatisfy { $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.05 }, landmark.id)
            }
        }
    }

    /// The arena is the hall the game's concerts and matches are held in.
    func testTheArenaIsTheEventVenue() throws {
        let venue = try XCTUnwrap(EventVenueCatalog.venue("tw02"))
        XCTAssertEqual(venue.englishName, "Taipei Arena")
        XCTAssertEqual(venue.latitude, Self.arena.latitude, accuracy: 0.000_01)
        XCTAssertEqual(venue.longitude, Self.arena.longitude, accuracy: 0.000_01)
    }

    /// The Hayashi store's cut corner looks north-east, at the crossing:
    /// nothing of it stands in that corner of its box, and both street
    /// fronts reach their sides of it.
    func testHayashisCornerLooksAtTheCrossing() throws {
        for full in [true, false] {
            let points = Self.hayashi.model(full: full).vertices
            let reach = { (east: Float, north: Float) in points.map { $0.x * east + $0.y * north }.max() ?? 0 }
            let half = Float(0.5).squareRoot()
            let corners = [(half, half), (half, -half), (-half, -half), (-half, half)].map { reach($0.0, $0.1) }
            XCTAssertEqual(corners.min(), corners[0], "\(full): \(corners)")
        }
    }

    func testOnTheMap() throws {
        for landmark in [Self.arena, Self.hayashi] {
            let id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)

            // On the highest ground under its foot, so none of it is in the
            // ground, its base down to the lowest, so none is in the air.
            // (`Map3DLandmarkPlinthTests` holds how far the base reaches.)
            let foot = try XCTUnwrap(landmark.model(full: true).footOutline())
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map { builder.drawnGround(x: $0.x, z: -$0.y) }
            let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
            XCTAssertEqual(landmark.plinth, Map3DPalette.concrete, id)
            XCTAssertEqual(try XCTUnwrap(builder.state.landmarks.placedGround[id]), high, accuracy: 0.05, id)
            XCTAssertLessThan(high - low, 1.5, "\(id): a step, no tower")
            print("DECISION-1922 \(id): ground \(low)-\(high) m")

            // No street drawn through it.
            let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            XCTAssertFalse(map.roads.isEmpty)
            for road in map.roads where road.bridgeLevel == 0 {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    for step in 0...20 {
                        let share = Double(step) / 20
                        let x = Double(a.x) + (Double(b.x) - Double(a.x)) * share, z = Double(a.z) + (Double(b.z) - Double(a.z)) * share
                        XCTAssertFalse(LandmarkMesh.contains(foot.ring, (x: Float(x), y: Float(-z))), "\(id): a road through it at \(x), \(z)")
                    }
                }
            }

            // The real buildings it covers are not drawn again.
            let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
            var hidden = 0, kept = 0
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let ring = building.rings.first, !ring.isEmpty else { continue }
                let points = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = points.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(points.count))
                guard hypot(middle.x, middle.z) < 150 else { continue }
                let off = builder.underLandmark(middle) || builder.underLandmark(outline: points)
                if off { hidden += 1 } else { kept += 1 }
                let inside = LandmarkMesh.contains(foot.ring, (x: middle.x, y: -middle.z))
                    || points.filter { LandmarkMesh.contains(foot.ring, (x: $0.x, y: -$0.z)) }.count * 3 > points.count
                if off || inside {
                    print("DECISION-1922 \(id): \(off ? "hidden" : "KEPT") \(points.count) corners, middle \(middle.x) \(-middle.z)")
                }
                XCTAssertTrue(off || !inside, "\(id): a real building drawn in it at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1922 \(id): \(hidden) hidden, \(kept) kept within 150 m")
            // Its own outline, and the one that stands against it (the
            // arena's metro exit, the shop sharing the store's west wall),
            // which the map's 4 m cells take with it; no other.
            XCTAssertEqual(hidden, 2, id)
            XCTAssertGreaterThan(kept, 0, "\(id): its neighbours stay")
        }
    }
}
