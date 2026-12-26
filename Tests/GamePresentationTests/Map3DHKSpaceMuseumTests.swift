import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1816: Hong Kong Space Museum (`hk-space-museum`) at 10 Salisbury
/// Road, Tsim Sha Tsui on the Hong Kong 3D map — white ellipsoidal geodesic
/// Space Theatre dome (20.40 m), concave-curved cantilevered exhibition wing,
/// vertical corner pylon, recessed dark-glazed entrance lobby, forecourt pool,
/// north-east exterior spiral stair, and low courtyard perimeter wall.
final class Map3DHKSpaceMuseumTests: XCTestCase {
    private static let landmark = Map3DHKSpaceMuseum.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    func testRegistrationMeshDecodingAndLocalGeometry() throws {
        let landmark = Self.landmark
        XCTAssertEqual(landmark.id, "hk-space-museum")
        XCTAssertEqual(landmark.map, "hongkong")
        XCTAssertEqual(landmark.latitude, 22.2942168, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 114.1718699, accuracy: 1e-7)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, landmark.id)
        XCTAssertEqual(landmark.glass, [5], "its dark panes, lit at night (decision 2242)")
        XCTAssertTrue(landmark.bandedGlass.isEmpty)

        // All 7 palette slots are pairwise distinct existing Map3DPalette constants,
        // with paneDark mapped to Map3DPalette.tymetroDark (#30363D, L* >= 20).
        XCTAssertEqual(Map3DHKSpaceMuseum.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.tankSteel,
            Map3DPalette.limestoneWarm,
            Map3DPalette.concrete,
            Map3DPalette.roofSlate,
            Map3DPalette.tymetroDark,
            Map3DPalette.water,
        ])
        XCTAssertEqual(Set(landmark.palette).count, 7)

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 2_654)
        XCTAssertEqual(far.indices.count / 3, 882)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far strictly less than half near")

        // Verify rotated outer bounds (93.13 × 68.07 × 20.40 m) and un-rotated
        // local 85.8° ENE Salisbury Road axis bounds (91.00 × 67.21 × 20.40 m),
        // with the dome apex in the east half (+X) at 20.40 m and west wing <= 13.0 m.
        let bearing = 85.8 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_local (85.8° ENE) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_local (355.8° NNW) in (east, north)
        let shiftE: Float = -4.35, shiftN: Float = -1.16             // undo `--centre` shift back to OSM origin

        for model in [near, far] {
            let name = model.full ? "near" : "far"
            XCTAssertFalse(model.vertices.isEmpty, name)
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, "\(name) foot at z=0")
            XCTAssertEqual(try XCTUnwrap(zs.max()), 20.40, accuracy: 0.02, "\(name) dome apex height")
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 93.13, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 68.07, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 7 palette slots")

            let localX = model.vertices.map { ($0.x + shiftE) * ux + ($0.y + shiftN) * uy }
            let localY = model.vertices.map { ($0.x + shiftE) * vx + ($0.y + shiftN) * vy }
            XCTAssertEqual(try XCTUnwrap(localX.max()) - localX.min()!, 91.00, accuracy: 0.05, "\(name) local X span")
            XCTAssertEqual(try XCTUnwrap(localY.max()) - localY.min()!, 67.21, accuracy: 0.05, "\(name) local Y span")

            let apexVert = try XCTUnwrap(model.vertices.max(by: { $0.z < $1.z }))
            let apexLocalX = (apexVert.x + shiftE) * ux + (apexVert.y + shiftN) * uy
            XCTAssertGreaterThan(apexLocalX, 5.0, "\(name) dome apex sits in east half (+X)")
            let westWingMaxZ = model.vertices.filter { (($0.x + shiftE) * ux + ($0.y + shiftN) * uy) < -14.0 }.map(\.z).max() ?? 0
            XCTAssertLessThanOrEqual(westWingMaxZ, 13.0, "\(name) west exhibition wing stays under 13.0 m")
            XCTAssertGreaterThanOrEqual(apexVert.z - westWingMaxZ, 5.5, "\(name) dome rises >= 5.5 m above west wing")
        }

        // Zero drift between near and far bounding boxes.
        let drift = Map3DLandmarkRegistryTests.drift(near: near, far: far)
        XCTAssertLessThanOrEqual(drift.level, 0.02)
        XCTAssertLessThanOrEqual(abs(drift.foot), 0.01)
        XCTAssertLessThanOrEqual(abs(drift.top), 0.01)
    }

    func testPlacementOnHongKongMapFootprintsGroundAndClearance() throws {
        let ground = try HongKongBaseMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))

        let landmark = Self.landmark
        // Verify RealWorldFrame compensated shift matches `--turn 4.2 --centre` (-4.35 m east, -1.16 m north) from OSM origin.
        let origin = frame.worldPosition(latitude: 22.2942272, longitude: 114.1719122)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let actualEast = (at.x - origin.x) / Self.metre
        let actualNorth = -(at.y - origin.y) / Self.metre
        XCTAssertEqual(actualEast, -4.35, accuracy: 0.01, "RealWorldFrame east compensation")
        XCTAssertEqual(actualNorth, -1.16, accuracy: 0.01, "RealWorldFrame north compensation")

        let half = 300 * Self.metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains(landmark.id), "hk-space-museum should be placed on Hong Kong map")

        // Verify terrain standing: Tsim Sha Tsui reclaimed waterfront is nearly flat
        // (5.00 m to 5.35 m, slope 0.35 m < 0.50 m) so the foot is never sunk.
        let stood = try Map3DLandmarkPlinthTests.built(landmark)
        let sunk = stood.high - stood.foot
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "hk-space-museum must not be sunk into Hong Kong drawnGround")

        // Verify near mesh stands upright near origin to full 20.40 m height above foot.
        let localVerts = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 60 }
        let maxY = try XCTUnwrap(localVerts.map(\.y).max())
        XCTAssertEqual(maxY - stood.foot, 20.40, accuracy: 0.15, "hk-space-museum stands upright to 20.40 m")

        // Verify clearance from every legacy HK landmark (Cultural Centre ~180 m, TST Clock Tower ~250 m)
        // and every other registered HK landmark (Peninsula Hotel ~106 m > 80 m).
        let near = landmark.model(full: true)
        let halfSelf = Map3DHongKongLandmark.body(of: near)
        for other in Map3DHongKongLandmark.allCases {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            let halfOther = Map3DHongKongLandmark.body(of: other.model(full: true))
            let clearance = Double(hypot(halfSelf.x, halfSelf.y) + hypot(halfOther.x, halfOther.y))
            XCTAssertGreaterThan(dist, clearance, "hk-space-museum clear of legacy \(other.rawValue) (dist=\(dist) m)")
        }
        for other in Map3DLandmarkRegistry.landmarks where other.map == "hongkong" && other.id != landmark.id {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            XCTAssertGreaterThan(dist, 80, "hk-space-museum clear of \(other.id) (dist=\(dist) m)")
        }

        // Verify no ground-level road centreline enters the museum interior (Salisbury Road passes north of the wing).
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        for road in map.roads where road.bridgeLevel == 0 {
            for pt in road.points {
                let scenePt = Map3DPoint(Float(pt.x), 0, Float(pt.z))
                if abs(scenePt.x) < 15 && abs(scenePt.z) < 15 {
                    XCTFail("hk-space-museum: ground-level road point (\(scenePt.x), \(scenePt.z)) enters museum core")
                }
            }
        }

        // Inspect real buildings.pmtiles footprints within 120 m: confirm the Space Museum's
        // own surveyed footprint(s) are suppressed by LandmarkPlan while neighbouring buildings stay drawn.
        let footprintTiles = try HongKongBuildingsTests.tiles()
        let footprints = Map3DFootprints(tiles: footprintTiles, frame: frame, region: region).buildings
        var suppressed = 0
        var nearbyKept = 0
        for building in footprints {
            guard let ring = building.rings.first, !ring.isEmpty else { continue }
            let pts = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let mid = Map3DPoint(pts.map(\.x).reduce(0, +) / Float(pts.count), 0, pts.map(\.z).reduce(0, +) / Float(pts.count))
            let dist = hypot(mid.x, mid.z)
            guard dist < 120 else { continue }
            let hidden = builder.underLandmark(mid) || builder.underLandmark(outline: pts)
            if hidden {
                // Only Space Museum's own 4 surveyed footprints (within 60 m of centre)
                // belong to this landmark; Peninsula Hotel and Cultural Centre sit > 90 m away.
                if dist < 60 { suppressed += 1 }
            } else {
                nearbyKept += 1
            }
        }
        XCTAssertGreaterThanOrEqual(suppressed, 4, "Space Museum's own surveyed footprints should be suppressed")
        XCTAssertGreaterThanOrEqual(nearbyKept, 8, "Neighbouring Tsim Sha Tsui buildings outside Space Museum should remain drawn")
    }
}
