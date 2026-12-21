import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1774: JR Shin-Tosu Station (`jp-station-shin-tosu`) on Kyushu's
/// (`fukuoka`) map — elevated Kyushu Shinkansen (`kyushushinkansen:KS`)
/// through-station main hall over the 2-island 4-track viaduct, stopping clear
/// north of the ground-level Nagasaki Main Line (`jrkyushu:RK`).
@MainActor
final class Map3DShinTosuStationTests: XCTestCase {
    static let shinTosu = Map3DShinTosuStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Registration metadata, near/far triangle counts, rotated outer bounds,
    /// local 154.1° axis dimensions, 8 distinct `Map3DPalette` slots, and
    /// vertical-only `paneSky` curtain glass (roof skylights stay plain).
    func testRegistrationAndModels() throws {
        let landmark = Self.shinTosu
        XCTAssertEqual(landmark.id, "jp-station-shin-tosu")
        XCTAssertEqual(landmark.map, "fukuoka")
        XCTAssertEqual(landmark.latitude, 33.3703684, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 130.4911351, accuracy: 1e-7)
        XCTAssertEqual(landmark.palette.count, 8)
        XCTAssertEqual(Set(landmark.palette).count, 8, "all 8 palette slots are pairwise distinct")
        XCTAssertEqual(landmark.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.concreteWalls[2],
            Map3DPalette.concrete,
            Map3DPalette.mtrSilver,
            Map3DPalette.roofSlate,
            Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
            Map3DPalette.commPanelGlass,
        ])
        XCTAssertEqual(landmark.glass, [6])
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.station?.railHeight, 10.7)
        XCTAssertEqual(landmark.station?.suppressesPlatforms, Map3DStationLandmark.PlatformSuppression.none)
        XCTAssertNotNil(Map3DLandmarkRegistry.registration(landmark.id))

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 4_080)
        XCTAssertEqual(far.indices.count / 3, 1_860)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far model under 50% of near")

        // Verify rotated outer bounds & local 154.1 deg axis dimensions (91.20 x 39.32 x 22.50 m)
        // plus elevated full-width through-clearance box (X in [-45.60, +45.60], Y in [-17.50, +18.00], Z in [10.55, 17.00]).
        let bearing = 154.1 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_B (154.1 deg SSE) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_B (64.1 deg ENE) in (east, north)
        for model in [near, far] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let name = model.full ? "near" : "far"
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), model.full ? 22.50 : 22.48, accuracy: 0.02, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 75.20, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 99.22, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 8 palette slots")

            let localX = model.vertices.map { $0.x * ux + $0.y * uy }
            let localY = model.vertices.map { $0.x * vx + $0.y * vy }
            XCTAssertEqual(try XCTUnwrap(localX.min()), -45.60, accuracy: 0.05, "\(name) local X min")
            XCTAssertEqual(try XCTUnwrap(localX.max()), 45.60, accuracy: 0.05, "\(name) local X max")
            XCTAssertEqual(try XCTUnwrap(localY.min()), -19.66, accuracy: 0.05, "\(name) local Y min")
            XCTAssertEqual(try XCTUnwrap(localY.max()), 19.66, accuracy: 0.05, "\(name) local Y max")

            // Verify zero vertices sit inside the interior elevated through-clearance corridor
            // (Y in [-17.45, +17.95], Z in [10.55, 17.00]) and deck/truss heights match spec.
            let insideCorridor = model.vertices.filter { v in
                let ly = v.x * vx + v.y * vy
                return ly > -17.45 && ly < 17.95 && v.z > 10.55 && v.z < 17.00
            }
            XCTAssertTrue(insideCorridor.isEmpty, "\(name): \(insideCorridor.count) vertices inside elevated through-clearance corridor")
            let overheadInside = model.vertices.filter { v in
                let ly = v.x * vx + v.y * vy
                return ly > -17.45 && ly < 17.95 && v.z >= 17.00
            }
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(overheadInside.map(\.z).min()), 17.19, "\(name) overhead truss >= 17.20 m")
            let deckInside = model.vertices.filter { v in
                let ly = v.x * vx + v.y * vy
                return ly > -17.45 && ly < 17.95 && v.z <= 10.55 && v.z >= 7.0
            }
            XCTAssertLessThanOrEqual(try XCTUnwrap(deckInside.map(\.z).max()), 10.51, "\(name) track deck <= 10.50 m")
        }

        // Only vertical `paneSky` curtain walls receive `curtainGlass`; `commPanelGlass` roof skylights stay plain.
        let curtain = near.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
        XCTAssertFalse(curtain.isEmpty)
        XCTAssertEqual(Set(curtain.map(\.color)), [Map3DPalette.paneSky])
        XCTAssertTrue(near.vertices.filter { $0.color == Map3DPalette.commPanelGlass }.allSatisfy { $0.layer == Map3DVertex.plain })
    }

    /// Stands as scenery on Kyushu's real ground (no terrain sinking), stands
    /// clear with 0.0% intrusion over the ground-level Relay Kamome
    /// (`jrkyushu:RK`) leaving >= 10 m clear south of `X_max = +45.60 m`,
    /// aligns its 10.7 m elevated rail height cleanly onto the Kyushu
    /// Shinkansen (`kyushushinkansen:KS`) viaduct (parallel within 1°, deck
    /// below rail - 0.30 m, truss at rail + 6.50 m, < 5% cut share, 0 m²
    /// after cut), suppresses generic station house, kit canopy, and real
    /// OSM building footprint while keeping elevated & surface platforms laid.
    func testStandsOverKyushuShinkansenAndClearsNagasakiMainLine() throws {
        let landmark = Self.shinTosu
        let near = landmark.model(full: true)
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)

        // 1. Scenery stand before any line is acquired + real OSM footprint suppression.
        let (sceneryBuilder, sceneryBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: session.world, heights: session.heights, railways: session.railways
        )
        XCTAssertTrue(sceneryBuilt.contains(landmark.id), "jp-station-shin-tosu stands as scenery before lines are bought")
        let frame0 = try XCTUnwrap(RealWorldFrame(world: session.world))
        var sceneryProbe = sceneryBuilder
        let sceneryPlace = sceneryProbe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame0)
        let foot = try XCTUnwrap(near.footOutline())
        let footGround = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            sceneryProbe.drawnGround(x: sceneryPlace.centre.x + $0.x, z: sceneryPlace.centre.z - $0.y)
        }
        let groundLow = try XCTUnwrap(footGround.min()), groundHigh = try XCTUnwrap(footGround.max())
        let sunk = groundHigh - (sceneryPlace.ground + foot.z)
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "floor stays clear of drawnGround (sunk=\(sunk) m)")

        // Verify the real OSM station building outline (`way/846318340`) is suppressed under the landmark.
        let buildings = try FukuokaBuildingsTests.allBuildings(latitude: landmark.latitude, longitude: landmark.longitude, reach: 100)
        let anchorWorld = frame0.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let anchorScene = sceneryBuilder.point(x: anchorWorld.x, y: anchorWorld.y, height: 0)
        let suppressedBuildings = buildings.filter { building in
            guard let ring = building.rings.first, ring.count >= 3 else { return false }
            let pts = ring.map { sceneryBuilder.point(x: $0.x, y: $0.y, height: 0) }
            let mid = pts.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(pts.count))
            return sceneryBuilder.underLandmark(mid) || sceneryBuilder.underLandmark(outline: pts)
        }
        XCTAssertFalse(suppressedBuildings.isEmpty, "real OSM station footprint under jp-station-shin-tosu is suppressed")
        XCTAssertTrue(sceneryBuilder.underLandmark(anchorScene), "station centre is covered by landmark plan")

        // 2. Acquire ground-level Relay Kamome (`jrkyushu:RK`) first:
        //    0.0% intrusion, south end `X_max = +45.60 m` stays >= 10 m clear of ground track.
        let rk = try XCTUnwrap(session.buyableRealLines.first { $0.id == RelayKamomeTests.id }, "missing \(RelayKamomeTests.id)")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: rk)), session.message?.text ?? "")
        let (rkBuilder, rkBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: session.world, heights: session.heights, railways: session.railways
        )
        XCTAssertTrue(rkBuilt.contains(landmark.id), "jp-station-shin-tosu stands with RK bought")
        var rkProbe = rkBuilder
        let rkPlace = rkProbe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame0)
        XCTAssertTrue(rkPlace.stands)
        XCTAssertEqual(rkPlace.intrusion, 0, accuracy: 0.01, "ground-level Nagasaki Main Line has 0 m² intrusion")

        // Measure distance from building's south end (+X_B = +45.60 m) to nearest `jrkyushu:RK` track point within corridor width.
        let bearingRad = 154.1 * Double.pi / 180
        let axisE = sin(bearingRad), axisN = cos(bearingRad)     // +X_B (154.1 deg SSE)
        let sideE = sin(bearingRad - .pi / 2), sideN = cos(bearingRad - .pi / 2) // +Y_B (64.1 deg ENE)
        var minRKAlongX = Double.infinity
        for alignment in session.world.railwaySnapshot().edges {
            let len = alignment.geometry.length
            let steps = max(2, Int(Double(len) / (5 * Self.metre)))
            for s in 0...steps {
                let pos = alignment.geometry.location(at: Int64(Double(len) * Double(s) / Double(steps))).position
                let east = (Double(pos.x) - anchorWorld.x) / Self.metre
                let north = -(Double(pos.y) - anchorWorld.y) / Self.metre
                let along = east * axisE + north * axisN
                let across = east * sideE + north * sideN
                if abs(across) <= 25 && along > 0 && along < 120 {
                    minRKAlongX = min(minRKAlongX, along)
                }
            }
        }
        let southClearance = minRKAlongX - 45.60
        XCTAssertGreaterThan(southClearance, 10.0, "south end X_max=+45.60 m clears ground-level RK track (minRKAlongX=\(minRKAlongX), gap=\(southClearance) m)")

        // 3. Acquire Kyushu Shinkansen (`kyushushinkansen:KS`) on the same world:
        //    Verify track bearing aligns with 154.1° (< 1°), railHeight 10.7 m aligns to drawn viaduct,
        //    cut share < 5% (<= 15%), 0 m² left after cut, generic station house & kit canopy suppressed,
        //    and both elevated Shinkansen + surface Relay Kamome platforms stay laid.
        let ks = try XCTUnwrap(session.buyableRealLines.first { $0.id == KyushuShinkansenTests.id }, "missing \(KyushuShinkansenTests.id)")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: ks)), session.message?.text ?? "")
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "新鳥栖" }?.id, "新鳥栖 station")
        let snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(
            round: landmark, world: world, heights: session.heights, railways: session.railways
        )
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let half = Map3DHongKongLandmark.body(of: near)
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-shin-tosu: Kyushu Shinkansen viaduct rails under it")
        let nearCut = place.room.intrusion(of: place.mesh(near))
        let farCut = place.room.intrusion(of: place.mesh(landmark.model(full: false)))

        // Measure actual `kyushushinkansen:KS` track bearing through Shin-Tosu.
        var bestAngleOff = Double.infinity
        for platform in snapshot.platforms where platform.platform.station == stop && platform.structure == .elevated && platform.points.count >= 2 {
            let a = platform.points.first!, b = platform.points.last!
            let de = Double(b.x - a.x), dn = -Double(b.y - a.y)
            var trackBrg = (atan2(de, dn) * 180 / .pi).truncatingRemainder(dividingBy: 180)
            if trackBrg < 0 { trackBrg += 180 }
            let modelBrg = 154.1
            let diff = min(abs(trackBrg - modelBrg), 180 - abs(trackBrg - modelBrg))
            bestAngleOff = min(bestAngleOff, diff)
        }
        XCTAssertLessThan(bestAngleOff, 1.0, "model 154.1° axis parallel to drawn KS platforms (off=\(bestAngleOff)°)")

        print("STATION-LANDMARK jp-station-shin-tosu: ground=\(place.ground) m, footGround=[\(groundLow)..\(groundHigh)] m (sunk=\(sunk) m), rails=\(String(describing: place.rails)), drawn=\(drawn) m, centre=\(place.centre), intrusion=\(place.intrusion) m² (\(place.share * 100)%) cut, nearCut=\(nearCut) m², farCut=\(farCut) m², angleOff=\(bestAngleOff)°, southGapToRK=\(southClearance) m, suppressedFootprints=\(suppressedBuildings.count), stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-shin-tosu must stand after RK+KS are bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-shin-tosu built after RK+KS are bought")
        XCTAssertLessThan(place.share, 0.05, "cut share well under 5% (budget 15%)")
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? 10.7), drawn, accuracy: 0.01, "aligned to KS viaduct rails")
        XCTAssertLessThan(nearCut, 0.01, "jp-station-shin-tosu near cut clear")
        XCTAssertLessThan(farCut, 0.01, "jp-station-shin-tosu far cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "新鳥栖 stands under jp-station-shin-tosu")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-shin-tosu")

        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        XCTAssertTrue(laidAtStop.contains { $0.structure == .elevated }, "elevated KS platforms stay laid")
        XCTAssertTrue(laidAtStop.contains { $0.structure == .surface }, "surface RK platforms stay laid")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-shin-tosu")
        }
    }
}
