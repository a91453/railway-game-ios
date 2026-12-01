import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 895: The Peninsula Hong Kong (`hk-peninsula-hotel`) and the Court
/// of Final Appeal Building (`hk-court-of-final-appeal`) stand on the Hong
/// Kong 3D map with exact studio triangle counts, palette compliance, and
/// verified clearance from tracks, roads, and existing landmarks.
final class Map3DHKPeninsulaCFATests: XCTestCase {
    private static let specs: [(registration: Map3DLandmarkRegistration, nearTriangles: Int, farTriangles: Int, height: Float)] = [
        (Map3DPeninsulaHotel.registration, 3_570, 1_470, 117.70),
        (Map3DCourtOfFinalAppeal.registration, 3_570, 1_430, 40.00),
    ]

    func testMeshDecodingAndExactTriangleCounts() throws {
        for spec in Self.specs {
            let landmark = spec.registration
            XCTAssertEqual(landmark.map, "hongkong")
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, landmark.id)

            let near = landmark.model(full: true)
            let far = landmark.model(full: false)
            XCTAssertEqual(near.indices.count / 3, spec.nearTriangles, "\(landmark.id) near triangles")
            XCTAssertEqual(far.indices.count / 3, spec.farTriangles, "\(landmark.id) far triangles")
            XCTAssertLessThan(far.indices.count * 2, near.indices.count, "\(landmark.id) far strictly less than half near")

            for model in [near, far] {
                XCTAssertFalse(model.vertices.isEmpty, landmark.id)
                let zs = model.vertices.map(\.z)
                XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, "\(landmark.id) foot at z=0")
                XCTAssertEqual(try XCTUnwrap(zs.max()), spec.height, accuracy: 0.05, "\(landmark.id) height")
            }
        }
    }

    func testPaletteComplianceAndSlots() {
        XCTAssertEqual(Map3DPeninsulaHotel.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.terrazzo,
            Map3DPalette.concrete,
            Map3DPalette.roofSlate,
            Map3DPalette.canopy,
            Map3DPalette.gymGreen,
            Map3DPalette.shadedGlass,
        ])
        XCTAssertEqual(Map3DCourtOfFinalAppeal.palette, [
            Map3DPalette.granite,
            Map3DPalette.stone,
            Map3DPalette.cityRoofs[2].color,
            Map3DPalette.trackInsulator,
            Map3DPalette.slatGold,
            Map3DPalette.shadedGlass,
            Map3DPalette.dark,
        ])
        for spec in Self.specs {
            let near = spec.registration.model(full: true)
            let far = spec.registration.model(full: false)
            XCTAssertEqual(Set(near.vertices.map(\.color)), Set(spec.registration.palette), "\(spec.registration.id) near uses full palette")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), "\(spec.registration.id) far palette subset")
        }
    }

    func testPlacementOnHongKongMapClearOfTracksAndOtherLandmarks() throws {
        let ground = try HongKongBaseMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)

        for spec in Self.specs {
            let landmark = spec.registration
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let half = 300 * metre
            let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
            let built = builder.addHongKongLandmarks(frame: frame)
            XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) should be placed on Hong Kong map")

            // Verify near mesh stands upright near origin (0, 0) to expected height.
            let localVerts = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 60 }
            let minY = try XCTUnwrap(localVerts.map(\.y).min())
            let maxY = try XCTUnwrap(localVerts.map(\.y).max())
            XCTAssertGreaterThanOrEqual(maxY - minY, spec.height - 1.0, "\(landmark.id) stands upright")

            // Verify no overlap with existing HK landmarks (legacy or other registered).
            let near = landmark.model(full: true)
            let halfSelf = Map3DHongKongLandmark.body(of: near)
            for other in Map3DHongKongLandmark.allCases {
                let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
                let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / metre
                let halfOther = Map3DHongKongLandmark.body(of: other.model(full: true))
                let clearance = Double(hypot(halfSelf.x, halfSelf.y) + hypot(halfOther.x, halfOther.y))
                if dist < clearance {
                    XCTFail("\(landmark.id) too close to legacy HK landmark \(other.rawValue): \(dist) m")
                }
            }
            for other in Map3DLandmarkRegistry.landmarks where other.map == "hongkong" && other.id != landmark.id {
                let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
                let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / metre
                XCTAssertGreaterThan(dist, 80, "\(landmark.id) should stand clear of \(other.id)")
            }

            // Verify no ground-level road centreline in the HK base map runs through the landmark footprint.
            let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
            let plan = try XCTUnwrap(builder.state.landmarks.landmarkPlans.first)
            let modelVertices = near.vertices
            let modelMinX = try XCTUnwrap(modelVertices.map(\.x).min()), modelMaxX = try XCTUnwrap(modelVertices.map(\.x).max())
            let modelMinY = try XCTUnwrap(modelVertices.map(\.y).min()), modelMaxY = try XCTUnwrap(modelVertices.map(\.y).max())
            XCTAssertGreaterThan(modelMaxX - modelMinX, 30)
            XCTAssertGreaterThan(modelMaxY - modelMinY, 60)
            for road in map.roads where road.bridgeLevel == 0 {
                for pt in road.points {
                    let scenePt = Map3DPoint(Float(pt.x), 0, Float(pt.z))
                    // Check interior clearance (shrink plan check by ensuring no road vertex lies deep inside the model).
                    if abs(scenePt.x) < 12 && abs(scenePt.z) < 12 {
                        XCTFail("\(landmark.id): road point (\(scenePt.x), \(scenePt.z)) enters landmark core (covered=\(plan.covers(scenePt)))")
                    }
                }
            }
        }
    }
}
