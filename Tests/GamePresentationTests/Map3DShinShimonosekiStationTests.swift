import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1778: JR Shin-Shimonoseki Station (`jp-station-shin-shimonoseki`)
/// on Kyushu's (`fukuoka`, Yamaguchi Prefecture) map — elevated Sanyo
/// Shinkansen (`sanyoshinkansen:SY`) twin-canopy through-station main hall
/// with an open-air central passing-track sky slot and east-side apartment
/// clearance.
@MainActor
final class Map3DShinShimonosekiStationTests: XCTestCase {
    static let shinShimonoseki = Map3DShinShimonosekiStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Registration metadata, near/far triangle counts, rotated outer bounds,
    /// local 10.2° NNE axis dimensions, elevated full-width through-clearance
    /// box, central open-air sky slot, 11 distinct `Map3DPalette` slots, and
    /// vertical-only `paneSky` + `commPanelGlass` curtain glass.
    func testRegistrationAndModels() throws {
        let landmark = Self.shinShimonoseki
        XCTAssertEqual(landmark.id, "jp-station-shin-shimonoseki")
        XCTAssertEqual(landmark.map, "fukuoka")
        XCTAssertEqual(landmark.latitude, 34.0080621, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 130.9492627, accuracy: 1e-7)
        XCTAssertEqual(landmark.palette.count, 11)
        XCTAssertEqual(Set(landmark.palette).count, 11, "all 11 palette slots are pairwise distinct")
        XCTAssertEqual(landmark.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.concreteWalls[2],
            Map3DPalette.concrete,
            Map3DPalette.mtrSilver,
            Map3DPalette.timber,
            Map3DPalette.redBrick,
            Map3DPalette.roofSlate,
            Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
            Map3DPalette.commPanelGlass,
            Map3DPalette.trackInsulator,
        ])
        XCTAssertEqual(landmark.glass, [8, 9])
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.station?.railHeight, 10.3)
        XCTAssertEqual(landmark.station?.suppressesPlatforms, Map3DStationLandmark.PlatformSuppression.none)
        XCTAssertNotNil(Map3DLandmarkRegistry.registration(landmark.id))

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 3_524)
        XCTAssertEqual(far.indices.count / 3, 1_508)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far model under 50% of near")

        // Verify rotated outer bounds & local 10.2° NNE axis dimensions
        // (110.00 × 45.45 × 18.80 m, `--centre` shifted by (-0.71 m east, +0.13 m north)),
        // elevated full-width through-clearance box (Y in [-17.50, +17.50], Z in [10.05, 16.50]),
        // and central open-air sky slot (Y in [-7.90, +7.90], Z > 10.05).
        let bearing = 10.2 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_B (10.2° NNE) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_B (280.2° WNW) in (east, north)
        let shiftE: Float = 0.71, shiftN: Float = -0.13             // undo `--centre` shift back to GSI origin
        for model in [near, far] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let name = model.full ? "near" : "far"
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), 18.80, accuracy: 0.02, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 64.21, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 116.31, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 11 palette slots")

            let localX = model.vertices.map { ($0.x + shiftE) * ux + ($0.y + shiftN) * uy }
            let localY = model.vertices.map { ($0.x + shiftE) * vx + ($0.y + shiftN) * vy }
            XCTAssertEqual(try XCTUnwrap(localX.min()), -55.00, accuracy: 0.05, "\(name) local X min")
            XCTAssertEqual(try XCTUnwrap(localX.max()), 55.00, accuracy: 0.05, "\(name) local X max")
            XCTAssertEqual(try XCTUnwrap(localY.min()), -23.45, accuracy: 0.05, "\(name) local Y min")
            XCTAssertEqual(try XCTUnwrap(localY.max()), 22.00, accuracy: 0.05, "\(name) local Y max")

            let insideCorridor = model.vertices.filter { v in
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return ly > -17.45 && ly < 17.45 && v.z > 10.05 && v.z < 16.50
            }
            XCTAssertTrue(insideCorridor.isEmpty, "\(name): \(insideCorridor.count) vertices inside elevated through-clearance corridor")

            let insideSkySlot = model.vertices.filter { v in
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return ly > -7.90 && ly < 7.90 && v.z > 10.05
            }
            XCTAssertTrue(insideSkySlot.isEmpty, "\(name): \(insideSkySlot.count) vertices inside central open-air sky slot")

            let overheadCanopies = model.vertices.filter { v in
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return abs(ly) >= 7.95 && abs(ly) <= 17.50 && v.z >= 16.50
            }
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(overheadCanopies.map(\.z).min()), 16.89, "\(name) canopy truss >= 16.90 m")

            let deckInside = model.vertices.filter { v in
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return ly > -17.45 && ly < 17.45 && v.z <= 10.05 && v.z >= 6.0
            }
            XCTAssertLessThanOrEqual(try XCTUnwrap(deckInside.map(\.z).max()), 10.01, "\(name) track deck <= 10.00 m")
        }

        // Only vertical `paneSky` and `commPanelGlass` curtain/lobby glass receive `curtainGlass`.
        let curtain = near.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
        XCTAssertFalse(curtain.isEmpty)
        XCTAssertEqual(Set(curtain.map(\.color)), [Map3DPalette.paneSky, Map3DPalette.commPanelGlass])
        XCTAssertTrue(curtain.allSatisfy { abs($0.nz) < 0.7 }, "curtainGlass applies only to vertical glazing")
    }

    /// Stands as scenery on Yamaguchi's real ground (0 m sinking) before any
    /// line is bought and when only Kyushu Shinkansen (`kyushushinkansen:KS`)
    /// is bought, preserves the neighbouring east-side apartment (`way/388983641`)
    /// with >= 1.50 m physical clearance, aligns its 10.3 m elevated rail
    /// height cleanly onto the Sanyo Shinkansen (`sanyoshinkansen:SY`) viaduct
    /// (parallel within 1°, 0.0% cut share, 0 m² left after cut, zero lateral
    /// shift), and suppresses the generic station house and kit canopy while
    /// keeping the elevated Shinkansen platforms laid.
    func testStandsOverSanyoShinkansenAndClearsEastApartment() throws {
        let landmark = Self.shinShimonoseki
        let near = landmark.model(full: true)
        let session = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            round: landmark, coverTiles: true, bundles: []
        )
        let frame0 = try XCTUnwrap(RealWorldFrame(world: session.world))

        // 1. Scenery stand before any line is acquired + ground fit + east apartment preservation.
        let (sceneryBuilder, sceneryBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: session.world, heights: session.heights, railways: session.railways
        )
        XCTAssertTrue(sceneryBuilt.contains(landmark.id), "jp-station-shin-shimonoseki stands as scenery before lines are bought")
        var sceneryProbe = sceneryBuilder
        let sceneryPlace = sceneryProbe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame0)
        let foot = try XCTUnwrap(near.footOutline())
        let footGround = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            sceneryProbe.drawnGround(x: sceneryPlace.centre.x + $0.x, z: sceneryPlace.centre.z - $0.y)
        }
        let groundLow = try XCTUnwrap(footGround.min()), groundHigh = try XCTUnwrap(footGround.max())
        let sunk = groundHigh - (sceneryPlace.ground + foot.z)
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "floor stays clear of drawnGround (sunk=\(sunk) m)")

        // Station centre is covered by the landmark plan (suppressing any generic / footprint building under it),
        // while the neighbouring OSM east-side apartment (`way/388983641`, mid ≈ +43 m east, -4 m north)
        // stays preserved and physically clear (>= 1.50 m east of the Y_min = -23.45 m east canopy).
        let anchorWorld = frame0.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let anchorScene = sceneryBuilder.point(x: anchorWorld.x, y: anchorWorld.y, height: 0)
        XCTAssertTrue(sceneryBuilder.underLandmark(anchorScene), "station centre is covered by landmark plan")

        let buildings = try FukuokaBuildingsTests.allBuildings(latitude: landmark.latitude, longitude: landmark.longitude, reach: 120)
        let bearingRad = 10.2 * Double.pi / 180
        let sideE = sin(bearingRad - .pi / 2), sideN = cos(bearingRad - .pi / 2) // +Y_B (280.2° WNW)
        var eastApartmentFound = false
        var eastApartmentGap = Double.infinity
        for building in buildings {
            guard let ring = building.rings.first, ring.count >= 3 else { continue }
            let midE = ring.reduce(0.0) { $0 + $1.x } / Double(ring.count) - anchorWorld.x
            let midN = -(ring.reduce(0.0) { $0 + $1.y } / Double(ring.count) - anchorWorld.y)
            let eastM = midE / Self.metre, northM = midN / Self.metre
            guard eastM > 25 && eastM < 60 && abs(northM) < 25 else { continue }
            eastApartmentFound = true
            let pts = ring.map { sceneryBuilder.point(x: $0.x, y: $0.y, height: 0) }
            let midPt = pts.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(pts.count))
            XCTAssertFalse(sceneryBuilder.underLandmark(midPt), "neighbouring east apartment is not falsely suppressed")
            XCTAssertFalse(sceneryBuilder.underLandmark(outline: pts), "neighbouring east apartment outline stays intact")
            // Measure westmost corner in station local Y_B (back at GSI origin: +0.71 m east, -0.13 m north).
            let maxLocalY = ring.map { p -> Double in
                let e = (p.x - anchorWorld.x) / Self.metre + 0.71
                let n = -(p.y - anchorWorld.y) / Self.metre - 0.13
                return e * sideE + n * sideN
            }.max() ?? -Double.infinity
            eastApartmentGap = min(eastApartmentGap, -23.45 - maxLocalY)
        }
        XCTAssertTrue(eastApartmentFound, "expected OSM east-side apartment way/388983641 in fukuokaBuildings")
        XCTAssertGreaterThan(eastApartmentGap, 1.50, "east canopy Y=-23.45 m clears east apartment >= 1.50 m (gap=\(eastApartmentGap) m)")

        // 2. Acquire Kyushu Shinkansen (`kyushushinkansen:KS`) first (prerequisite for SY):
        //    Shin-Shimonoseki still stands cleanly as scenery with 0.0 m² intrusion.
        try TimetableCheckupAllBoughtTests.buyTogether([KyushuShinkansenTests.id], in: session)
        let (ksBuilder, ksBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: session.world, heights: session.heights, railways: session.railways
        )
        XCTAssertTrue(ksBuilt.contains(landmark.id), "jp-station-shin-shimonoseki stands with KS bought")
        var ksProbe = ksBuilder
        let ksPlace = ksProbe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame0)
        XCTAssertTrue(ksPlace.stands)
        XCTAssertEqual(ksPlace.intrusion, 0, accuracy: 0.01, "0 m² intrusion before SY is bought")

        // 3. Acquire Sanyo Shinkansen (`sanyoshinkansen:SY`):
        //    Verify track bearing aligns with 10.2° (< 1°), railHeight 10.3 m aligns to drawn viaduct,
        //    0.0% cut share (<= 15%), 0 m² left after cut, generic station house & kit canopy suppressed,
        //    and elevated Shinkansen platforms stay laid (`suppressesPlatforms: .none`).
        try TimetableCheckupAllBoughtTests.buyTogether([SanyoShinkansenTests.id], in: session)
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "新下關" }?.id, "新下關 station")
        let snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(
            round: landmark, world: world, heights: session.heights, railways: session.railways
        )
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let half = Map3DHongKongLandmark.body(of: near)
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-shin-shimonoseki: Sanyo Shinkansen viaduct rails under it")
        let nearCut = place.room.intrusion(of: place.mesh(near))
        let farCut = place.room.intrusion(of: place.mesh(landmark.model(full: false)))

        var bestAngleOff = Double.infinity
        for platform in snapshot.platforms where platform.platform.station == stop && platform.structure == .elevated && platform.points.count >= 2 {
            let a = platform.points.first!, b = platform.points.last!
            let de = Double(b.x - a.x), dn = -Double(b.y - a.y)
            var trackBrg = (atan2(de, dn) * 180 / .pi).truncatingRemainder(dividingBy: 180)
            if trackBrg < 0 { trackBrg += 180 }
            let modelBrg = 10.2
            let diff = min(abs(trackBrg - modelBrg), 180 - abs(trackBrg - modelBrg))
            bestAngleOff = min(bestAngleOff, diff)
        }
        XCTAssertLessThan(bestAngleOff, 1.0, "model 10.2° axis parallel to drawn SY platforms (off=\(bestAngleOff)°)")

        print("STATION-LANDMARK jp-station-shin-shimonoseki: ground=\(place.ground) m, footGround=[\(groundLow)..\(groundHigh)] m (sunk=\(sunk) m), rails=\(String(describing: place.rails)), drawn=\(drawn) m, centre=\(place.centre), intrusion=\(place.intrusion) m² (\(place.share * 100)%) cut, nearCut=\(nearCut) m², farCut=\(farCut) m², angleOff=\(bestAngleOff)°, eastApartmentGap=\(eastApartmentGap) m, stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-shin-shimonoseki must stand after KS+SY are bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-shin-shimonoseki built after KS+SY are bought")
        XCTAssertLessThan(place.share, 0.01, "cut share well under 1% (budget 15%)")
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? 10.3), drawn, accuracy: 0.01, "aligned to SY viaduct rails")
        XCTAssertLessThan(nearCut, 0.01, "jp-station-shin-shimonoseki near cut clear")
        XCTAssertLessThan(farCut, 0.01, "jp-station-shin-shimonoseki far cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "新下關 stands under jp-station-shin-shimonoseki")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-shin-shimonoseki")

        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        XCTAssertTrue(laidAtStop.contains { $0.structure == .elevated }, "elevated SY platforms stay laid")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-shin-shimonoseki")
        }
    }
}
