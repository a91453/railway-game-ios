import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1841: Hong Kong Kai Tak Stadium (`hk-kai-tak-stadium`) at Kai Tak
/// Sports Park, Kowloon on the Hong Kong 3D map — 50,000-seat elongated oval
/// bowl (225.80 × 280.80 × 55.00 m, true-north axis), four-band triangulated
/// iridescent blue-to-lilac facade cladding, closed white retractable roof
/// panels flanked by twin north-south silver main trusses, three serrated-edge
/// recessed openings (south, north-east, north-west), recessed dark ground
/// perimeter with 49 columns, and south / north-east entrance boxes.
final class Map3DHKKaiTakStadiumTests: XCTestCase {
    private static let landmark = Map3DHKKaiTakStadium.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    func testRegistrationMeshDecodingHashesAndLocalGeometry() throws {
        let landmark = Self.landmark
        XCTAssertEqual(landmark.id, "hk-kai-tak-stadium")
        XCTAssertEqual(landmark.map, "hongkong")
        XCTAssertEqual(landmark.latitude, 22.3222132, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 114.1973556, accuracy: 1e-7)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, landmark.id)
        XCTAssertEqual(landmark.glass, [6, 7], "its blue panes and its dark ones, lit at night (decision 2242)")
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.plinth, Map3DPalette.concrete)
        XCTAssertEqual(landmark.sink, 0)
        XCTAssertNil(landmark.station)

        // All 8 palette slots are pairwise distinct existing Map3DPalette constants
        // (0 custom colours; paneDark -> tymetroDark #30363D, L* >= 20).
        XCTAssertEqual(Map3DHKKaiTakStadium.palette, [
            Map3DPalette.cityRoofs[4].color,
            Map3DPalette.trimBlue,
            Map3DPalette.e500Roof,
            Map3DPalette.tymetroLilac,
            Map3DPalette.tileWhite,
            Map3DPalette.tankSteel,
            Map3DPalette.roofSlate,
            Map3DPalette.tymetroDark,
        ])
        XCTAssertEqual(Map3DPalette.cityRoofs[4].color, Map3DColor.rgb(0x2D68AC))
        XCTAssertEqual(Set(landmark.palette).count, 8)

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 5_154)
        XCTAssertEqual(far.indices.count / 3, 2_482)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far strictly less than half near (48.2%)")
        // Decision 2242: its windows and the crown's lilac band lit.
        XCTAssertEqual(Map3DLandmarkRegistryTests.hash(near), "8e35eb0f228edc57")
        XCTAssertEqual(Map3DLandmarkRegistryTests.hash(far), "a751a3d9d49ff751")

        for model in [near, far] {
            let name = model.full ? "near" : "far"
            XCTAssertFalse(model.vertices.isEmpty, name)
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, "\(name) foot at z=0")
            XCTAssertEqual(try XCTUnwrap(zs.max()), 55.00, accuracy: 0.02, "\(name) closed roof seam apex")
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 225.80, accuracy: 0.05, "\(name) east-west span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 280.80, accuracy: 0.05, "\(name) north-south span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east-west")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north-south")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 8 palette slots")

            // Verify four-band shell colour vertical gradient ordering:
            // shellLowerBlue < shellMidPurple < shellUpperPurple < shellCrownLilac.
            func meanZ(_ colour: UInt32) -> Float {
                let zs = model.vertices.filter { $0.color == colour }.map(\.z)
                return zs.isEmpty ? 0 : zs.reduce(0, +) / Float(zs.count)
            }
            let zLower = meanZ(Map3DPalette.cityRoofs[4].color)
            let zMid = meanZ(Map3DPalette.trimBlue)
            let zUpper = meanZ(Map3DPalette.e500Roof)
            let zCrown = meanZ(Map3DPalette.tymetroLilac)
            XCTAssertLessThan(zLower, zMid, "\(name) shellLowerBlue below shellMidPurple")
            XCTAssertLessThan(zMid, zUpper, "\(name) shellMidPurple below shellUpperPurple")
            XCTAssertLessThan(zUpper, zCrown, "\(name) shellUpperPurple below shellCrownLilac")

            // Closed retractable roof (tileWhite) reaches the upper roof crown (53–55 m).
            let whiteRoofZs = model.vertices.filter { $0.color == Map3DPalette.tileWhite }.map(\.z)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(whiteRoofZs.max()), 54.0, "\(name) white roof crown")
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(whiteRoofZs.min()), 48.0, "\(name) white roof stays on roof deck")
        }

        // Zero drift between near and far bounding boxes.
        let drift = Map3DLandmarkRegistryTests.drift(near: near, far: far)
        XCTAssertLessThanOrEqual(drift.level, 0.02)
        XCTAssertLessThanOrEqual(abs(drift.foot), 0.01)
        XCTAssertLessThanOrEqual(abs(drift.top), 0.01)
    }

    func testPlacementOnHongKongMapGroundFootprintsClearanceAndAndroidPack() throws {
        let ground = try HongKongBaseMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))

        let landmark = Self.landmark
        // Verify RealWorldFrame compensated shift matches outline.py SHIFT (-0.80 m east, -1.59 m north).
        let surveyOrigin = frame.worldPosition(latitude: 22.3222275, longitude: 114.1973634)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let actualEast = (at.x - surveyOrigin.x) / Self.metre
        let actualNorth = -(at.y - surveyOrigin.y) / Self.metre
        XCTAssertEqual(actualEast, -0.80, accuracy: 0.02, "RealWorldFrame east compensation")
        XCTAssertEqual(actualNorth, -1.59, accuracy: 0.02, "RealWorldFrame north compensation")

        // Verify alignment with EventVenueCatalog `hk01` (Kai Tak Stadium / 啟德主場館).
        let venue = try XCTUnwrap(EventVenueCatalog.venues.first { $0.id == "hk01" })
        let venueAt = frame.worldPosition(latitude: venue.latitude, longitude: venue.longitude)
        let venueDist = hypot(at.x - venueAt.x, at.y - venueAt.y) / Self.metre
        XCTAssertLessThan(venueDist, 1.0, "hk-kai-tak-stadium aligns with EventVenueCatalog hk01 (dist=\(venueDist) m)")

        let half = 500 * Self.metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains(landmark.id), "hk-kai-tak-stadium should be placed on Hong Kong map")

        // Verify terrain grounding: Hong Kong's 64 m drawnGround slopes ~2.98 m across
        // the 225.80 × 280.80 m footprint (5.00–7.98 m), so the explicit concrete plinth
        // stands the stadium level on high ground (zero uphill sinking, keeping the 8.4 m
        // south and north-east entrance boxes completely unburied) and skirts cleanly
        // below the lowest terrain sample without floating.
        let stood = try Map3DLandmarkPlinthTests.built(landmark)
        XCTAssertGreaterThan(stood.high - stood.low, 2.0, "Kai Tak terrain slope > 2 m requires concrete plinth")
        XCTAssertLessThan(stood.high - stood.low, LandmarkMesh.plinthMost, "in-game drawnGround relief stays well below plinthMost (6 m)")
        XCTAssertEqual(stood.foot, stood.high, accuracy: 0.05, "hk-kai-tak-stadium foot on highest drawnGround")
        XCTAssertLessThanOrEqual(stood.lowest, stood.low - LandmarkMesh.plinthTuck + 0.05, "concrete plinth tucked below lowest ground")
        XCTAssertTrue(stood.colours.contains(Map3DPalette.concrete), "concrete plinth colour present")
        let sunk = stood.high - stood.foot
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "hk-kai-tak-stadium must not sink into drawnGround")
        XCTAssertLessThan(sunk, 0.05, "8.4 m entrance boxes stay completely unburied")

        // Verify near mesh stands upright near origin to full 55.00 m height above foot.
        let localVerts = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 150 }
        let maxY = try XCTUnwrap(localVerts.map(\.y).max())
        XCTAssertEqual(maxY - stood.foot, 55.00, accuracy: 0.15, "hk-kai-tak-stadium stands upright to 55.00 m")

        // Verify clearance from every legacy HK landmark and every other registered HK landmark.
        let near = landmark.model(full: true)
        let halfSelf = Map3DHongKongLandmark.body(of: near)
        for other in Map3DHongKongLandmark.allCases {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            let halfOther = Map3DHongKongLandmark.body(of: other.model(full: true))
            let clearance = Double(hypot(halfSelf.x, halfSelf.y) + hypot(halfOther.x, halfOther.y))
            XCTAssertGreaterThan(dist, clearance, "hk-kai-tak-stadium clear of legacy \(other.rawValue) (dist=\(dist) m)")
        }
        for other in Map3DLandmarkRegistry.landmarks where other.map == "hongkong" && other.id != landmark.id {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            // Decision 2519: the Walled City's Yamen is 1.3 km off, so the
            // two circles round them, as over the legacy ones.
            // Decision 2550: and the Kwun Yum Temple in Hung Hom 1,975 m.
            // Decision 2571: and Maryknoll Convent School in Kowloon Tong 1,961 m.
            // Decision 2578: and the Hau Wong Temple in Kowloon City 1.5 km.
            let clearance = Double(hypot(halfSelf.x, halfSelf.y) + hypot(other.size.x, other.size.y) / 2)
            let closer = [Map3DHKWalledCityYamen.registration.id, Map3DHKHungHomKwunYumTemple.registration.id, Map3DHKMaryknollConventSchool.registration.id,
                          Map3DHKHauWongTemple.registration.id]
            XCTAssertGreaterThan(dist, closer.contains(other.id) ? clearance : 2_000, "hk-kai-tak-stadium clear of \(other.id) (dist=\(dist) m)")
        }

        // Verify no ground-level road centreline enters the stadium footprint.
        let foot = try XCTUnwrap(near.footOutline())
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        for road in map.roads where road.bridgeLevel == 0 {
            for pt in road.points {
                let x = Float(pt.x), y = Float(-pt.z)
                XCTAssertFalse(LandmarkMesh.contains(foot.ring, (x: x, y: y)),
                               "hk-kai-tak-stadium: ground-level road point (\(x), \(y)) enters stadium footprint")
            }
        }

        // Inspect real buildings.pmtiles footprints within 450 m: confirm Kai Tak Stadium's
        // surveyed footprints are suppressed by LandmarkPlan while neighbouring Kai Tak /
        // Kowloon City buildings stay drawn.
        let footprintTiles = try HongKongBuildingsTests.tiles()
        let footprints = Map3DFootprints(tiles: footprintTiles, frame: frame, region: region).buildings
        var suppressedInside = 0
        var nearbyKept = 0
        for building in footprints {
            guard let ring = building.rings.first, !ring.isEmpty else { continue }
            let pts = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let mid = Map3DPoint(pts.map(\.x).reduce(0, +) / Float(pts.count), 0, pts.map(\.z).reduce(0, +) / Float(pts.count))
            let dist = hypot(mid.x, mid.z)
            guard dist < 450 else { continue }
            let hidden = builder.underLandmark(mid) || builder.underLandmark(outline: pts)
            if hidden {
                if abs(mid.x) <= 130 && abs(-mid.z) <= 160 { suppressedInside += 1 }
            } else {
                nearbyKept += 1
            }
        }
        XCTAssertGreaterThanOrEqual(suppressedInside, 2, "Kai Tak Stadium surveyed footprints should be suppressed")
        XCTAssertGreaterThanOrEqual(nearbyKept, 100, "Neighbouring Kai Tak / Kowloon City buildings should remain drawn")

        // Verify Android Hong Kong regional pack includes hk-kai-tak-stadium with matching anchor.
        let manifest = AndroidScene3DRegionalPacks.manifest(for: .hongKong)
        XCTAssertTrue(manifest.landmarkMeshNames.contains(landmark.id), "Android Hong Kong regional pack includes hk-kai-tak-stadium")
        let anchor = try XCTUnwrap(manifest.anchors.first { $0.name == landmark.id })
        XCTAssertEqual(anchor.latitude, landmark.latitude, accuracy: 1e-7)
        XCTAssertEqual(anchor.longitude, landmark.longitude, accuracy: 1e-7)
        XCTAssertEqual(anchor.baseHeight, 0)
    }

    @MainActor
    func testStandsClearOfTuenMaLineAndNearbyMTRStations() async throws {
        let session = try HongKongMapTests.hongKong(demo: true)
        let view = WorldRegion(bounds: session.world.bounds)
        let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true) {
            $0.lineKey == "hkmtr|TML"
        }
        XCTAssertEqual(outcome?.lines, 1, session.message?.text ?? "")

        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.landmark
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)

        // Verify clearance from MTR Sung Wong Toi (宋皇臺) and Kai Tak (啟德) stations
        // and from every real Hong Kong MTR track centreline point.
        let railways = try XCTUnwrap(session.railways)
        let sungWongToi = try XCTUnwrap(railways.stations.first { $0.system.id == "hkmtr" && $0.chinese == "宋皇臺" })
        let kaiTak = try XCTUnwrap(railways.stations.first { $0.system.id == "hkmtr" && $0.chinese == "啟德" })
        let swtAt = frame.worldPosition(latitude: sungWongToi.coordinate.latitude, longitude: sungWongToi.coordinate.longitude)
        let ktAt = frame.worldPosition(latitude: kaiTak.coordinate.latitude, longitude: kaiTak.coordinate.longitude)
        XCTAssertGreaterThan(hypot(at.x - swtAt.x, at.y - swtAt.y) / Self.metre, 700.0, "clear of MTR Sung Wong Toi Station")
        XCTAssertGreaterThan(hypot(at.x - ktAt.x, at.y - ktAt.y) / Self.metre, 900.0, "clear of MTR Kai Tak Station")

        for line in railways.lines where line.system.id == "hkmtr" {
            for pt in line.points {
                let p = frame.worldPosition(latitude: pt.latitude, longitude: pt.longitude)
                let dist = hypot(at.x - p.x, at.y - p.y) / Self.metre
                XCTAssertGreaterThan(dist, 600.0, "hk-kai-tak-stadium clear of \(line.lineKey) track (dist=\(dist) m)")
            }
        }

        let half = 500 * Self.metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id), "hk-kai-tak-stadium should stand with Tuen Ma Line laid")

        // Verify an underground tunnel below does not suppress Kai Tak Stadium.
        let middle = builder.point(x: at.x, y: at.y, height: 0)
        let line = stride(from: Float(-140), through: 140, by: 4).map { middle + Map3DPoint($0, 0, 0) }
        var tunnelBuilder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: session.heights)
        tunnelBuilder.state.track.trackLines = [(line, .tunnel)]
        XCTAssertTrue(tunnelBuilder.addHongKongLandmarks(frame: frame).contains(landmark.id), "underground tunnel must not block hk-kai-tak-stadium")
    }
}
