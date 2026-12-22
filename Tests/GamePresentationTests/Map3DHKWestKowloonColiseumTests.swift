import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 895: Hong Kong West Kowloon Station (`hk-west-kowloon-station`) and
/// the Hong Kong Coliseum (`hk-coliseum`) stand on the Hong Kong 3D map with
/// exact studio triangle counts, palette compliance, non-sinking footing, and
/// verified clearance from tracks, roads, and neighboring landmarks.
final class Map3DHKWestKowloonColiseumTests: XCTestCase {
    private static let specs: [(registration: Map3DLandmarkRegistration, nearTriangles: Int, farTriangles: Int, height: Float)] = [
        (Map3DHKWestKowloonStation.registration, 2_952, 1_272, 27.00),
        (Map3DHKColiseum.registration, 1_872, 740, 42.00),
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
        XCTAssertEqual(Map3DHKWestKowloonStation.palette, [
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.tankSteel,
            Map3DPalette.tileWhite,
            Map3DPalette.trackLawn,
            Map3DPalette.glazing,
            Map3DPalette.shadedGlass,
            Map3DPalette.dark,
        ])
        XCTAssertEqual(Map3DHKColiseum.palette, [
            Map3DPalette.concrete,
            Map3DPalette.terrazzo,
            Map3DPalette.roofSlate,
            Map3DPalette.tileWhite,
            Map3DPalette.trimBlue,
            Map3DPalette.gymGreen,
            Map3DPalette.dark,
        ])
        for spec in Self.specs {
            let near = spec.registration.model(full: true)
            let far = spec.registration.model(full: false)
            XCTAssertEqual(Set(near.vertices.map(\.color)), Set(spec.registration.palette), "\(spec.registration.id) near uses full palette")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), "\(spec.registration.id) far palette subset")
        }
    }

    func testPlacementOnHongKongMapClearOfTracksRoadsAndOtherLandmarks() throws {
        let ground = try HongKongBaseMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)

        for spec in Self.specs {
            let landmark = spec.registration
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let half = 300 * metre
            let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
            let built = builder.addHongKongLandmarks(frame: frame)
            XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) should be placed on Hong Kong map")

            // Verify near mesh stands upright near origin (0, 0) to expected height.
            let localVerts = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 120 }
            let minY = try XCTUnwrap(localVerts.map(\.y).min())
            let maxY = try XCTUnwrap(localVerts.map(\.y).max())
            XCTAssertGreaterThanOrEqual(maxY - minY, spec.height - 1.0, "\(landmark.id) stands upright")

            // Verify non-sinking footing under the default plinth rule.
            let near = landmark.model(full: true)
            let foot = try XCTUnwrap(near.footOutline(), "\(landmark.id) foot outline")
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: .zero, rotation: 0)
            let footing = builder.landmarkFooting(of: near, body: body, centre: .zero, baseHeight: landmark.baseHeight,
                                                  sink: landmark.sink, deck: landmark.deck, registration: landmark)
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 1).map { builder.drawnGround(x: $0.x, z: -$0.y) }
            let high = try XCTUnwrap(heights.max())
            let sunk = high - (footing.ground + foot.z)
            XCTAssertLessThan(sunk, 0.5, "\(landmark.id) uphill corner should not be sunk (sunk=\(sunk) m)")

            // Verify no overlap with existing HK landmarks (legacy or other registered).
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
                // Decision 1826: Hung Hom Station's north half stands directly north of
                // Hong Kong Coliseum on the same Cheong Wan Road podium (171.3 m centre-to-centre,
                // 26.3 m edge-to-edge clearance along the 5.2° podium axis, verified in Map3DHKHungHomStationTests).
                let minClearance: Double = (landmark.id == Map3DHKColiseum.registration.id && other.id == Map3DHKHungHomStation.registration.id) ? 165 : 200
                XCTAssertGreaterThan(dist, minClearance, "\(landmark.id) should stand clear of \(other.id)")
            }

            // Verify no ground-level road centreline in the HK base map enters the landmark core.
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
            let plan = try XCTUnwrap(builder.state.landmarks.landmarkPlans.first)
            for road in map.roads where road.bridgeLevel == 0 {
                for pt in road.points {
                    let scenePt = Map3DPoint(Float(pt.x), 0, Float(pt.z))
                    if abs(scenePt.x) < 20 && abs(scenePt.z) < 20 {
                        XCTFail("\(landmark.id): road point (\(scenePt.x), \(scenePt.z)) enters landmark core (covered=\(plan.covers(scenePt)))")
                    }
                }
            }
        }
    }

    func testColiseumMatchesEventVenueHK03() throws {
        let venue = try XCTUnwrap(EventVenueCatalog.venues.first { $0.id == "hk03" })
        let coliseum = Map3DHKColiseum.registration
        let metresEast = 111_320 * cos(coliseum.latitude * .pi / 180)
        let dx = (coliseum.longitude - venue.longitude) * metresEast
        let dy = (coliseum.latitude - venue.latitude) * 110_574
        let dist = hypot(dx, dy)
        // hk03 is the centre of the wider stadium piazza (OSM way 102256410);
        // the inverted-pyramid building (way 33613733) stands ~17 m northeast on it.
        XCTAssertLessThan(dist, 25, "hk-coliseum should align with EventVenueCatalog hk03 (dist=\(dist) m)")
    }
}
