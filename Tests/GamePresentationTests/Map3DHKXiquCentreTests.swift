import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1837: Hong Kong Xiqu Centre (`hk-xiqu-centre`) at 88 Austin Road
/// West, West Kowloon Cultural District on the Hong Kong 3D map — rounded
/// aluminium-fin lantern facade (92.88 × 72.90 × 40.00 m along bearing 85.6°),
/// three parted-curtain corner arches with deeply recessed dark atria, pale top
/// rim band, and opera-red facade slits and main-atrium ceiling oval.
final class Map3DHKXiquCentreTests: XCTestCase {
    private static let landmark = Map3DHKXiquCentre.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    func testRegistrationMeshDecodingAndLocalGeometry() throws {
        let landmark = Self.landmark
        XCTAssertEqual(landmark.id, "hk-xiqu-centre")
        XCTAssertEqual(landmark.map, "hongkong")
        XCTAssertEqual(landmark.latitude, 22.3021579, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 114.1672137, accuracy: 1e-7)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, landmark.id)
        XCTAssertEqual(landmark.glass, [4, 5], "its blue panes and its dark ones, lit at night (decision 2242)")
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.plinth, Map3DPalette.concrete)
        XCTAssertNil(landmark.station)

        // All 7 palette slots are pairwise distinct existing Map3DPalette constants,
        // with paneDark -> tymetroDark (#30363D, L* >= 20) and operaRed -> shopColours[6] (#9A3E52).
        XCTAssertEqual(Map3DHKXiquCentre.palette, [
            Map3DPalette.mtrFrontSilver,
            Map3DPalette.steel,
            Map3DPalette.tileWhite,
            Map3DPalette.roofSlate,
            Map3DPalette.glazing,
            Map3DPalette.tymetroDark,
            Map3DPalette.shopColours[6],
        ])
        XCTAssertEqual(Map3DPalette.shopColours[6], Map3DColor.rgb(0x9A3E52))
        XCTAssertEqual(Set(landmark.palette).count, 7)

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 2_990)
        XCTAssertEqual(far.indices.count / 3, 1_376)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far strictly less than half near")

        // Verify rotated outer bounds (near 92.80 × 76.89 × 40.00 m) and un-rotated
        // local 85.6° ENE Canton Road / Austin Road West axis bounds (92.88 × 72.90 × 40.00 m).
        let bearing = 85.6 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_local (85.6° ENE) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_local (355.6° NNW) in (east, north)
        let shiftE: Float = -1.82, shiftN: Float = -0.42             // undo `--centre` shift back to GLB origin

        for model in [near, far] {
            let name = model.full ? "near" : "far"
            XCTAssertFalse(model.vertices.isEmpty, name)
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, "\(name) foot at z=0")
            XCTAssertEqual(try XCTUnwrap(zs.max()), 40.00, accuracy: 0.02, "\(name) roof plant top")
            if model.full {
                XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 92.80, accuracy: 0.05, "\(name) east span")
                XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 76.89, accuracy: 0.05, "\(name) north span")
                XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
                XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            } else {
                XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 92.59, accuracy: 0.05, "\(name) east span")
                XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 76.89, accuracy: 0.05, "\(name) north span")
            }
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 7 palette slots")

            let localX = model.vertices.map { ($0.x + shiftE) * ux + ($0.y + shiftN) * uy }
            let localY = model.vertices.map { ($0.x + shiftE) * vx + ($0.y + shiftN) * vy }
            XCTAssertEqual(try XCTUnwrap(localX.max()) - localX.min()!, 92.88, accuracy: 0.05, "\(name) local X span")
            XCTAssertEqual(try XCTUnwrap(localY.max()) - localY.min()!, 72.90, accuracy: 0.05, "\(name) local Y span")

            // Top pale rim band (tileWhite) at 38.0 m and stepped roof plant (roofSlate) to 40.0 m.
            let rimMaxZ = model.vertices.filter { $0.color == Map3DPalette.tileWhite }.map(\.z).max() ?? 0
            XCTAssertEqual(rimMaxZ, 38.00, accuracy: 0.10, "\(name) pale rim band top at 38.0 m")
            let roofMaxZ = model.vertices.filter { $0.color == Map3DPalette.roofSlate }.map(\.z).max() ?? 0
            XCTAssertEqual(roofMaxZ, 40.00, accuracy: 0.05, "\(name) roof plant top at 40.0 m")
        }

        // Near-to-far bounding-box drift stays small (<= 0.15 m level, 0 m foot/top).
        let drift = Map3DLandmarkRegistryTests.drift(near: near, far: far)
        XCTAssertLessThanOrEqual(drift.level, 0.15)
        XCTAssertLessThanOrEqual(abs(drift.foot), 0.01)
        XCTAssertLessThanOrEqual(abs(drift.top), 0.01)
    }

    func testPlacementOnHongKongMapFootprintsGroundAndClearance() throws {
        let ground = try HongKongBaseMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))

        let landmark = Self.landmark
        // Verify RealWorldFrame compensated shift matches local SHIFT rotated +4.4° + `--turn 4.4 --centre`.
        let surveyOrigin = frame.worldPosition(latitude: 22.3021722, longitude: 114.1671927)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let actualEast = (at.x - surveyOrigin.x) / Self.metre
        let actualNorth = -(at.y - surveyOrigin.y) / Self.metre
        XCTAssertEqual(actualEast, 2.17, accuracy: 0.02, "RealWorldFrame east compensation")
        XCTAssertEqual(actualNorth, -1.59, accuracy: 0.02, "RealWorldFrame north compensation")

        let half = 400 * Self.metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains(landmark.id), "hk-xiqu-centre should be placed on Hong Kong map")
        XCTAssertTrue(built.contains(Map3DHKWestKowloonStation.registration.id), "hk-west-kowloon-station should stand nearby")

        // Verify terrain standing: Hong Kong's 64 m drawnGround slopes ~1.68 m
        // across the West Kowloon excavation dip up to Canton Road (5.10–6.78 m),
        // so the explicit concrete plinth stands on the high ground (sunk < 0.05 m)
        // and tucks cleanly below the lowest terrain sample.
        let stood = try Map3DLandmarkPlinthTests.built(landmark)
        XCTAssertGreaterThan(stood.high - stood.low, 1.0, "Xiqu Centre terrain slope > 1 m requires concrete plinth")
        XCTAssertEqual(stood.foot, stood.high, accuracy: 0.05, "hk-xiqu-centre foot on highest drawnGround")
        XCTAssertLessThanOrEqual(stood.lowest, stood.low - LandmarkMesh.plinthTuck + 0.05, "concrete plinth tucked below lowest ground")
        XCTAssertTrue(stood.colours.contains(Map3DPalette.concrete), "concrete plinth colour present")
        let sunk = stood.high - stood.foot
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "hk-xiqu-centre must not be sunk into Hong Kong drawnGround")

        // Verify near mesh stands upright near origin to full 40.00 m height above foot.
        let localVerts = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 60 }
        let maxY = try XCTUnwrap(localVerts.map(\.y).max())
        XCTAssertEqual(maxY - stood.foot, 40.00, accuracy: 0.15, "hk-xiqu-centre stands upright to 40.00 m")

        // Verify clearance from Hong Kong West Kowloon Station (`hk-west-kowloon-station`).
        let wks = Map3DHKWestKowloonStation.registration
        let wksAt = frame.worldPosition(latitude: wks.latitude, longitude: wks.longitude)
        let wksEast = Float((wksAt.x - at.x) / Self.metre)
        let wksNorth = Float(-(wksAt.y - at.y) / Self.metre)
        let wksCentreDist = hypot(wksEast, wksNorth)

        let near = landmark.model(full: true)
        let wksNear = wks.model(full: true)
        var minEdgeDist = Float.greatestFiniteMagnitude
        for v in near.vertices {
            for w in wksNear.vertices {
                let d = hypot(v.x - (w.x + wksEast), v.y - (w.y + wksNorth))
                if d < minEdgeDist { minEdgeDist = d }
            }
        }
        let eastGap = try XCTUnwrap(near.vertices.map(\.x).min()) - XCTUnwrap(wksNear.vertices.map { $0.x + wksEast }.max())
        let northGap = try XCTUnwrap(wksNear.vertices.map { $0.y + wksNorth }.min()) - XCTUnwrap(near.vertices.map(\.y).max())
        XCTAssertGreaterThan(wksCentreDist, 265.0, "hk-xiqu-centre centre clear of hk-west-kowloon-station (dist=\(wksCentreDist) m)")
        XCTAssertGreaterThan(eastGap, 60.0, "world-east AABB clearance to hk-west-kowloon-station >= 60 m (actual=\(eastGap) m)")
        XCTAssertGreaterThan(northGap, 70.0, "world-north AABB clearance to hk-west-kowloon-station >= 70 m (actual=\(northGap) m)")
        XCTAssertGreaterThan(minEdgeDist, 110.0, "hk-xiqu-centre vertex edge clear of hk-west-kowloon-station (actual=\(minEdgeDist) m)")

        // Verify clearance from every legacy HK landmark and every other registered HK landmark.
        let halfSelf = Map3DHongKongLandmark.body(of: near)
        for other in Map3DHongKongLandmark.allCases {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            let halfOther = Map3DHongKongLandmark.body(of: other.model(full: true))
            let clearance = Double(hypot(halfSelf.x, halfSelf.y) + hypot(halfOther.x, halfOther.y))
            XCTAssertGreaterThan(dist, clearance, "hk-xiqu-centre clear of legacy \(other.rawValue) (dist=\(dist) m)")
        }
        for other in Map3DLandmarkRegistry.landmarks where other.map == "hongkong" && other.id != landmark.id {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            XCTAssertGreaterThan(dist, 200, "hk-xiqu-centre clear of \(other.id) (dist=\(dist) m)")
        }

        // Verify no ground-level road centreline enters the theatre core.
        let bearing = 85.6 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2)
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        for road in map.roads where road.bridgeLevel == 0 {
            for pt in road.points {
                let lx = Float(pt.x) * ux + Float(-pt.z) * uy
                let ly = Float(pt.x) * vx + Float(-pt.z) * vy
                if abs(lx) < 35 && abs(ly) < 25 {
                    XCTFail("hk-xiqu-centre: ground-level road point local=(\(lx), \(ly)) enters theatre interior")
                }
            }
        }

        // Inspect real buildings.pmtiles footprints within 250 m: confirm Xiqu Centre's
        // own surveyed footprint is suppressed by LandmarkPlan while neighbouring buildings stay drawn.
        let footprintTiles = try HongKongBuildingsTests.tiles()
        let footprints = Map3DFootprints(tiles: footprintTiles, frame: frame, region: region).buildings
        var suppressedInside = 0
        var nearbyKept = 0
        for building in footprints {
            guard let ring = building.rings.first, !ring.isEmpty else { continue }
            let pts = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let mid = Map3DPoint(pts.map(\.x).reduce(0, +) / Float(pts.count), 0, pts.map(\.z).reduce(0, +) / Float(pts.count))
            let dist = hypot(mid.x, mid.z)
            guard dist < 250 else { continue }
            let hidden = builder.underLandmark(mid) || builder.underLandmark(outline: pts)
            let lx = mid.x * ux + (-mid.z) * uy
            let ly = mid.x * vx + (-mid.z) * vy
            if hidden {
                if abs(lx) <= 55 && abs(ly) <= 45 { suppressedInside += 1 }
            } else {
                nearbyKept += 1
            }
        }
        XCTAssertGreaterThanOrEqual(suppressedInside, 1, "Xiqu Centre surveyed footprint should be suppressed")
        XCTAssertGreaterThanOrEqual(nearbyKept, 50, "Neighbouring West Kowloon / Jordan buildings should remain drawn")
    }

    @MainActor
    func testStandsWithAirportExpressAndTungChungLinesBoughtAndOverTunnel() throws {
        let session = try HongKongMapTests.hongKong()
        for id in ["hkmtr:TCL", "hkmtr:AEL"] {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
            let offer = session.realLineOffer(for: line)
            XCTAssertNil(offer.problem, "\(id): \(offer.problem ?? "")")
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(session.message?.text ?? "")")
        }

        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.landmark
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)

        // Verify clearance from MTR Austin Station (柯士甸, Tuen Ma Line, underground).
        let railways = try XCTUnwrap(session.railways)
        let austin = try XCTUnwrap(railways.stations.first { $0.system.id == "hkmtr" && $0.chinese == "柯士甸" })
        let austinAt = frame.worldPosition(latitude: austin.coordinate.latitude, longitude: austin.coordinate.longitude)
        let austinDist = hypot(at.x - austinAt.x, at.y - austinAt.y) / Self.metre
        XCTAssertGreaterThan(austinDist, 220.0, "hk-xiqu-centre clear of MTR Austin Station (dist=\(austinDist) m)")

        let half = 400 * Self.metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id), "hk-xiqu-centre should stand with Tung Chung and Airport Express lines bought")
        XCTAssertTrue(built.contains(Map3DHKWestKowloonStation.registration.id), "hk-west-kowloon-station should also stand")

        // Verify an underground tunnel (e.g. Tuen Ma Line / XRL tunnel below) does not suppress Xiqu Centre.
        let middle = builder.point(x: at.x, y: at.y, height: 0)
        let line = stride(from: Float(-60), through: 60, by: 2).map { middle + Map3DPoint($0, 0, 0) }
        var tunnelBuilder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: session.heights)
        tunnelBuilder.state.track.trackLines = [(line, .tunnel)]
        XCTAssertTrue(tunnelBuilder.addHongKongLandmarks(frame: frame).contains(landmark.id), "underground tunnel must not block hk-xiqu-centre")
    }
}
