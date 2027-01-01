import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1826: Hong Kong Hung Hom Station north half (`hk-hung-hom-station`)
/// on the Hong Kong 3D map — 11-crest cantilevered white wave-roof Exit C
/// concourse, nine-band multi-storey north-west car park tower (46.80 m),
/// south-west office block, twin forecourt canopies, and colonnaded elevated
/// podium truncated strictly clear of Hong Kong Coliseum (`hk-coliseum`).
final class Map3DHKHungHomStationTests: XCTestCase {
    private static let landmark = Map3DHKHungHomStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    func testRegistrationMeshDecodingAndLocalGeometry() throws {
        let landmark = Self.landmark
        XCTAssertEqual(landmark.id, "hk-hung-hom-station")
        XCTAssertEqual(landmark.map, "hongkong")
        XCTAssertEqual(landmark.latitude, 22.302946, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 114.181895, accuracy: 1e-7)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, landmark.id)
        XCTAssertEqual(landmark.glass, [5, 6], "its windows, lit at night (decision 2242)")
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.plinth, Map3DPalette.concrete)
        XCTAssertNil(landmark.station)

        // All 7 palette slots are pairwise distinct existing Map3DPalette constants,
        // with paneBlue -> mtrCharcoal (#464B51) and paneDark -> tymetroDark (#30363D, L* >= 20).
        XCTAssertEqual(Map3DHKHungHomStation.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.concrete,
            Map3DPalette.terrazzo,
            Map3DPalette.roofSlate,
            Map3DPalette.mtrCharcoal,
            Map3DPalette.tymetroDark,
        ])
        XCTAssertEqual(Set(landmark.palette).count, 7)

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 5_492)
        XCTAssertEqual(far.indices.count / 3, 2_416)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far strictly less than half near")

        // Verify rotated outer bounds (166.60 × 202.82 × 46.80 m) and un-rotated
        // local 5.2° NNE podium axis bounds (150.00 × 190.00 × 46.80 m).
        let bearing = 5.2 * Float.pi / 180
        // +X_local is bearing 95.2° ESE (east = cos 5.2°, north = -sin 5.2°)
        // +Y_local is bearing 5.2°  NNE (east = sin 5.2°, north =  cos 5.2°)
        let ux = cos(bearing), uy = -sin(bearing)
        let vx = sin(bearing), vy = cos(bearing)

        for model in [near, far] {
            let name = model.full ? "near" : "far"
            XCTAssertFalse(model.vertices.isEmpty, name)
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, "\(name) foot at z=0")
            XCTAssertEqual(try XCTUnwrap(zs.max()), 46.80, accuracy: 0.02, "\(name) car park lift house apex")
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 166.60, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 202.82, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 7 palette slots")

            let localX = model.vertices.map { $0.x * ux + $0.y * uy }
            let localY = model.vertices.map { $0.x * vx + $0.y * vy }
            XCTAssertEqual(try XCTUnwrap(localX.max()) - localX.min()!, 150.00, accuracy: 0.05, "\(name) local X span")
            XCTAssertEqual(try XCTUnwrap(localY.max()) - localY.min()!, 190.00, accuracy: 0.05, "\(name) local Y span")
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(localY.min()), -95.05, "\(name) south boundary truncated at Y = -95 m")

            // Car park apex sits in the north-west quadrant (local X < 0, Y > 0) at 46.80 m,
            // rising > 24 m above the east wave-roof concourse (local X > 0, crest 20.35 m).
            let apexVert = try XCTUnwrap(model.vertices.max(by: { $0.z < $1.z }))
            let apexLocalX = apexVert.x * ux + apexVert.y * uy
            let apexLocalY = apexVert.x * vx + apexVert.y * vy
            XCTAssertLessThan(apexLocalX, -10.0, "\(name) car park apex in west half (-X)")
            XCTAssertGreaterThan(apexLocalY, 0.0, "\(name) car park apex in north half (+Y)")
            let eastHallMaxZ = model.vertices.filter { ($0.x * ux + $0.y * uy) > 5.0 }.map(\.z).max() ?? 0
            XCTAssertEqual(eastHallMaxZ, 20.35, accuracy: 0.15, "\(name) east concourse wave crest height")
            XCTAssertGreaterThanOrEqual(apexVert.z - eastHallMaxZ, 24.0, "\(name) car park rises >= 24 m above wave roof")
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
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)

        let half = 400 * Self.metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains(landmark.id), "hk-hung-hom-station should be placed on Hong Kong map")
        XCTAssertTrue(built.contains(Map3DHKColiseum.registration.id), "hk-coliseum should stand beside hk-hung-hom-station")

        // Verify terrain standing: Hung Hom podium drawnGround slopes ~5.88 m (11.08–16.96 m),
        // so the explicit concrete plinth stands on the high ground (sunk < 0.05 m) and tucks
        // cleanly below the lowest terrain sample.
        let stood = try Map3DLandmarkPlinthTests.built(landmark)
        XCTAssertGreaterThan(stood.high - stood.low, 5.0, "Hung Hom terrain slope > 5 m requires plinth")
        XCTAssertEqual(stood.foot, stood.high, accuracy: 0.05, "hk-hung-hom-station foot on highest drawnGround")
        XCTAssertLessThanOrEqual(stood.lowest, stood.low - LandmarkMesh.plinthTuck + 0.05, "concrete plinth tucked below lowest ground")
        XCTAssertTrue(stood.colours.contains(Map3DPalette.concrete), "concrete plinth colour present")
        let sunk = stood.high - stood.foot
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "hk-hung-hom-station must not be sunk into Hong Kong drawnGround")

        // Verify near mesh stands upright near origin to full 46.80 m height above foot.
        let localVerts = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 110 }
        let maxY = try XCTUnwrap(localVerts.map(\.y).max())
        XCTAssertEqual(maxY - stood.foot, 46.80, accuracy: 0.15, "hk-hung-hom-station stands upright to 46.80 m")

        // Verify zero overlap and exact separation from Hong Kong Coliseum (`hk-coliseum`)
        // in both RealWorldFrame world-north coordinates and the shared 5.2° NNE podium axis.
        let coliseum = Map3DHKColiseum.registration
        let colAt = frame.worldPosition(latitude: coliseum.latitude, longitude: coliseum.longitude)
        let colEast = Float((colAt.x - at.x) / Self.metre)
        let colNorth = Float(-(colAt.y - at.y) / Self.metre)
        let colDist = hypot(colEast, colNorth)
        XCTAssertGreaterThan(colDist, 165.0, "hk-hung-hom-station centre clear of hk-coliseum (dist=\(colDist) m)")

        let bearing = 5.2 * Float.pi / 180
        let ux = cos(bearing), uy = -sin(bearing)
        let vx = sin(bearing), vy = cos(bearing)
        let near = landmark.model(full: true)
        let colNear = coliseum.model(full: true)
        let hhMinLocalY = try XCTUnwrap(near.vertices.map { $0.x * vx + $0.y * vy }.min())
        let colMaxLocalY = try XCTUnwrap(colNear.vertices.map { ($0.x + colEast) * vx + ($0.y + colNorth) * vy }.max())
        let localYGap = hhMinLocalY - colMaxLocalY
        XCTAssertGreaterThan(localYGap, 25.0, "podium-axis edge clearance to hk-coliseum >= 25 m (actual=\(localYGap) m)")

        let hhMinWorldNorth = try XCTUnwrap(near.vertices.map(\.y).min())
        let colMaxWorldNorth = try XCTUnwrap(colNear.vertices.map { $0.y + colNorth }.max())
        let worldNorthGap = hhMinWorldNorth - colMaxWorldNorth
        XCTAssertGreaterThan(worldNorthGap, 17.0, "world-north AABB clearance to hk-coliseum >= 17 m (actual=\(worldNorthGap) m)")

        // Verify clearance from every legacy HK landmark and every other registered HK landmark.
        let halfSelf = Map3DHongKongLandmark.body(of: near)
        for other in Map3DHongKongLandmark.allCases {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            let halfOther = Map3DHongKongLandmark.body(of: other.model(full: true))
            let clearance = Double(hypot(halfSelf.x, halfSelf.y) + hypot(halfOther.x, halfOther.y))
            XCTAssertGreaterThan(dist, clearance, "hk-hung-hom-station clear of legacy \(other.rawValue) (dist=\(dist) m)")
        }
        for other in Map3DLandmarkRegistry.landmarks where other.map == "hongkong" && other.id != landmark.id {
            let otherAt = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            let dist = hypot(at.x - otherAt.x, at.y - otherAt.y) / Self.metre
            // Decision 2492: St Andrew's Church is 970 m away over Tsim Sha Tsui.
            // Decision 2545: the Museum of History 474 m, 221 m being their half diagonals together.
            // Decision 2550: the Kwun Yum Temple is 696 m away and the Kowloon Union Church 996 m, over Tsim Sha Tsui too.
            let minClearance: Double = switch other.id {
            case coliseum.id: 165
            case Map3DHKStAndrewsChurch.registration.id: 900
            case Map3DHKMuseumOfHistory.registration.id: 450
            case Map3DHKHungHomKwunYumTemple.registration.id: 650
            case Map3DHKKowloonUnionChurch.registration.id: 950
            default: 1_000
            }
            XCTAssertGreaterThan(dist, minClearance, "hk-hung-hom-station clear of \(other.id) (dist=\(dist) m)")
        }

        // Verify no ground-level road centreline enters the station podium interior.
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        for road in map.roads where road.bridgeLevel == 0 {
            for pt in road.points {
                let lx = Float(pt.x) * ux + Float(-pt.z) * uy
                let ly = Float(pt.x) * vx + Float(-pt.z) * vy
                if abs(lx) < 70 && abs(ly) < 90 {
                    XCTFail("hk-hung-hom-station: ground-level road point local=(\(lx), \(ly)) enters station podium")
                }
            }
        }

        // Inspect real buildings.pmtiles footprints within 250 m: confirm the north-half
        // station footprints (concourse, car park, office block, podium sections) are
        // suppressed by LandmarkPlan while neighbouring Kowloon buildings stay drawn.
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
                if abs(lx) <= 80 && abs(ly) <= 100 { suppressedInside += 1 }
            } else {
                nearbyKept += 1
            }
        }
        XCTAssertGreaterThanOrEqual(suppressedInside, 11, "Hung Hom Station north-half surveyed footprints should be suppressed")
        XCTAssertGreaterThanOrEqual(nearbyKept, 30, "Neighbouring Hung Hom buildings outside station podium should remain drawn")
    }

    @MainActor
    func testStandsWithEastRailAndTuenMaLinesLaid() async throws {
        let session = try HongKongMapTests.hongKong(demo: true)
        let view = WorldRegion(bounds: session.world.bounds)
        let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true) {
            $0.lineKey == "hkmtr|EAL" || $0.lineKey == "hkmtr|TML"
        }
        XCTAssertEqual(outcome?.lines, 2, session.message?.text ?? "")

        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.landmark
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Self.metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id), "hk-hung-hom-station should stand with East Rail and Tuen Ma lines laid")
        XCTAssertTrue(built.contains(Map3DHKColiseum.registration.id), "hk-coliseum should also stand with East Rail and Tuen Ma lines laid")
    }
}
