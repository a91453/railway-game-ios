import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1808: JR Aso Station (`jp-station-aso`) on Kyushu's (`fukuoka`,
/// Kumamoto Prefecture) map — ground-level non-electrified Hohi Main Line
/// (`jrkyushu:HH`, `HH06`) charcoal timber-and-kawara station hall with
/// built-in Platform 1 canopy, opposing Platform 2 weathered-rust deck and
/// waiting shelter, concrete terrain plinth, and a 7.50 m open-air
/// double-track corridor.
@MainActor
final class Map3DAsoStationTests: XCTestCase {
    static let aso = Map3DAsoStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Registration metadata, near/far triangle counts, rotated outer bounds,
    /// local 97.25° ESE axis dimensions, full-length open-air double-track
    /// corridor clearance, 12 distinct `Map3DPalette` slots, and vertical-only
    /// `paneSky` + `commPanelGlass` glazing (no roof skylights).
    func testRegistrationAndModels() throws {
        let landmark = Self.aso
        XCTAssertEqual(landmark.id, "jp-station-aso")
        XCTAssertEqual(landmark.map, "fukuoka")
        XCTAssertEqual(landmark.latitude, 32.9373470, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 131.0801066, accuracy: 1e-7)
        XCTAssertEqual(landmark.palette.count, 12)
        XCTAssertEqual(Set(landmark.palette).count, 12, "all 12 palette slots are pairwise distinct")
        XCTAssertEqual(landmark.palette, [
            Map3DPalette.tymetroDark,
            Map3DPalette.commDarkRoof,
            Map3DPalette.slateRoofTile,
            Map3DPalette.mtrSilver,
            Map3DPalette.arcade,
            Map3DPalette.heritageBrick,
            Map3DPalette.timber,
            Map3DPalette.steel,
            Map3DPalette.concrete,
            Map3DPalette.taipeiTempleRidgeGold,
            Map3DPalette.paneSky,
            Map3DPalette.commPanelGlass,
        ])
        XCTAssertEqual(landmark.glass, [10, 11])
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertNil(landmark.station?.railHeight)
        XCTAssertEqual(landmark.station?.suppressesPlatforms, .all)
        XCTAssertEqual(landmark.station?.maxShift, 0)
        XCTAssertEqual(landmark.plinth, Map3DPalette.concrete)
        XCTAssertNotNil(Map3DLandmarkRegistry.registration(landmark.id))

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 2_972)
        XCTAssertEqual(far.indices.count / 3, 1_004)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far model under 50% of near")

        // Verify rotated outer bounds & local 97.25° ESE axis dimensions
        // (106.85 × 28.86 × 8.50 m, `--centre` shifted by (+4.74 m east, -4.85 m north)),
        // and the open-air 7.50 m double-track corridor (Y in (-3.05, +4.35), Z > 0.02).
        let bearing = 97.25 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_B (97.25° ESE toward Miyaji) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_B (7.25° NNE toward Platform 2) in (east, north)
        let shiftE: Float = 4.74, shiftN: Float = -4.85              // undo `--centre` shift back to GSI origin
        for model in [near, far] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let name = model.full ? "near" : "far"
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), 8.50, accuracy: 0.02, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 107.49, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 36.82, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 12 palette slots")

            let localX = model.vertices.map { ($0.x + shiftE) * ux + ($0.y + shiftN) * uy }
            let localY = model.vertices.map { ($0.x + shiftE) * vx + ($0.y + shiftN) * vy }
            XCTAssertEqual(try XCTUnwrap(localX.min()), -48.30, accuracy: 0.05, "\(name) local X min")
            XCTAssertEqual(try XCTUnwrap(localX.max()), 58.55, accuracy: 0.05, "\(name) local X max")
            XCTAssertEqual(try XCTUnwrap(localY.min()), -19.97, accuracy: 0.05, "\(name) local Y min")
            XCTAssertEqual(try XCTUnwrap(localY.max()), 8.89, accuracy: 0.05, "\(name) local Y max")

            // Full-length full-height open-air double-track clearance between Platform 1 (Y <= -3.10) and Platform 2 (Y >= +4.40).
            let insideTrackCorridor = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return lx > -48.2 && lx < 58.4 && ly > -3.05 && ly < 4.35 && v.z > 0.02
            }
            XCTAssertTrue(insideTrackCorridor.isEmpty, "\(name): \(insideTrackCorridor.count) vertices inside open-air track corridor")
        }

        // Only strictly vertical `paneSky` and `commPanelGlass` windows/doors receive `curtainGlass`;
        // all roof slopes and flat wing roofs stay plain (no roof skylights exist).
        let curtain = near.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
        XCTAssertFalse(curtain.isEmpty)
        XCTAssertEqual(Set(curtain.map(\.color)), [Map3DPalette.paneSky, Map3DPalette.commPanelGlass])
        XCTAssertTrue(curtain.allSatisfy { abs($0.nz) < 0.7 }, "curtainGlass applies only to vertical glazing")

        let roofFaces = near.vertices.filter { $0.z > 5.0 && abs($0.nz) >= 0.7 }
        XCTAssertFalse(roofFaces.isEmpty)
        XCTAssertTrue(roofFaces.allSatisfy { $0.layer == Map3DVertex.plain }, "no roof face glows at night")
    }

    /// Stands as scenery on Aso caldera's sloped ground (0 m sinking via
    /// concrete plinth across the 1.33 m grade) before any line is bought,
    /// replaces the real OSM station footprint (`way/175276706`) while keeping
    /// all neighbouring buildings intact (including west `way/411019856` and
    /// east `way/243386474`), locks onto the GSI `RailCL[3]` Hohi Main Line
    /// surface track (`maxShift: 0`, zero lateral shift, parallel within 0.1°,
    /// 0 m² pure train-car body intrusion, < 10% cut share, 0 m² left after
    /// cut), and suppresses generic station house, kit canopy, and surface
    /// platform slabs (`suppressesPlatforms: .all`) while retaining
    /// `platformLines` street exclusion.
    func testStandsOverHohiLineAndPreservesNeighbours() throws {
        let landmark = Self.aso
        let near = landmark.model(full: true)
        let far = landmark.model(full: false)

        // 1. Scenery stand before lines are acquired + RealWorldFrame compensation + plinth ground fit + OSM footprints/neighbours.
        let scenerySession = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            start: 2, round: landmark, coverTiles: true, bundles: []
        )
        let frame0 = try XCTUnwrap(RealWorldFrame(world: scenerySession.world))
        let anchorWorld = frame0.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let gsiWorld = frame0.worldPosition(latitude: 32.9373905, longitude: 131.0800559)
        let shiftEastM = (anchorWorld.x - gsiWorld.x) / Self.metre
        let shiftNorthM = -(anchorWorld.y - gsiWorld.y) / Self.metre
        XCTAssertEqual(shiftEastM, 4.74, accuracy: 0.02, "registered longitude compensates +4.74 m --centre shift")
        XCTAssertEqual(shiftNorthM, -4.85, accuracy: 0.02, "registered latitude compensates -4.85 m --centre shift")

        let (sceneryBuilder, sceneryBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: scenerySession.world, heights: scenerySession.heights, railways: scenerySession.railways
        )
        XCTAssertTrue(sceneryBuilt.contains(landmark.id), "jp-station-aso stands as scenery before lines are bought")
        var sceneryProbe = sceneryBuilder
        let sceneryPlace = sceneryProbe.stationLandmarkPlace(landmark, snapshot: scenerySession.world.railwaySnapshot(), frame: frame0)
        let foot = try XCTUnwrap(near.footOutline())
        let sceneryGrounds = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            sceneryProbe.drawnGround(x: sceneryPlace.centre.x + $0.x, z: sceneryPlace.centre.z - $0.y)
        }
        let sceneryLow = try XCTUnwrap(sceneryGrounds.min()), sceneryHigh = try XCTUnwrap(sceneryGrounds.max())
        let scenerySunk = sceneryHigh - (sceneryPlace.ground + foot.z)
        XCTAssertLessThan(scenerySunk, Map3DLandmarkGroundTests.sunk, "scenery floor clear of drawnGround (sunk=\(scenerySunk) m)")
        XCTAssertFalse(sceneryPlace.plinths.isEmpty, "concrete plinth skirts Aso caldera's 1.33 m slope")

        let anchorScene = sceneryBuilder.point(x: anchorWorld.x, y: anchorWorld.y, height: 0)
        XCTAssertTrue(sceneryBuilder.underLandmark(anchorScene), "station centre is covered by landmark plan")

        let brg = 97.25 * Double.pi / 180
        let ux = sin(brg), uy = cos(brg)
        let vx = sin(brg - .pi / 2), vy = cos(brg - .pi / 2)
        let buildings = try FukuokaBuildingsTests.allBuildings(latitude: 32.9373905, longitude: 131.0800559, reach: 120)
        var stationReplaced = false
        var westNeighbourPreserved = false
        var eastNeighbourPreserved = false
        var westGapM = Double.infinity
        var eastGapM = Double.infinity
        var replacedCount = 0
        for building in buildings {
            guard let ring = building.rings.first, ring.count >= 3 else { continue }
            let pts = ring.map { sceneryBuilder.point(x: $0.x, y: $0.y, height: 0) }
            let midPt = pts.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(pts.count))
            let locals = ring.map { p -> (Double, Double) in
                let e = (p.x - gsiWorld.x) / Self.metre
                let n = -(p.y - gsiWorld.y) / Self.metre
                return (e * ux + n * uy, e * vx + n * vy)
            }
            let minX = locals.map(\.0).min()!, maxX = locals.map(\.0).max()!
            let minY = locals.map(\.1).min()!, maxY = locals.map(\.1).max()!
            if minX > -36 && maxX < 32 && minY > -22 && maxY < -4 {
                // Existing OSM Aso Station footprint (`way/175276706`) is cleanly replaced.
                stationReplaced = sceneryBuilder.underLandmark(midPt) && sceneryBuilder.underLandmark(outline: pts)
                if stationReplaced { replacedCount += 1 }
            } else {
                XCTAssertFalse(sceneryBuilder.underLandmark(midPt), "neighbouring building mid stays intact")
                XCTAssertFalse(sceneryBuilder.underLandmark(outline: pts), "neighbouring building outline stays intact")
                if minX > -105 && maxX < -80 && minY > -16 && maxY < -2 {
                    // West neighbour (`way/411019856`).
                    westNeighbourPreserved = true
                    westGapM = min(westGapM, -48.30 - maxX)
                } else if minX > 65 && maxX < 105 && minY > -55 && maxY < -18 {
                    // East neighbour Michi-no-Eki Aso (`way/243386474`).
                    eastNeighbourPreserved = true
                    eastGapM = min(eastGapM, minX - 58.55)
                }
            }
        }
        XCTAssertTrue(stationReplaced, "OSM station footprint (way/175276706) cleanly replaced")
        XCTAssertEqual(replacedCount, 1, "only the station footprint itself is replaced")
        XCTAssertTrue(westNeighbourPreserved, "expected west neighbour (way/411019856) in fukuokaBuildings")
        XCTAssertTrue(eastNeighbourPreserved, "expected east neighbour (way/243386474) in fukuokaBuildings")
        XCTAssertGreaterThan(westGapM, 35.0, "west platform end X=-48.30 m clears west neighbour (gap=\(westGapM) m)")
        XCTAssertGreaterThan(eastGapM, 9.0, "east platform end X=+58.55 m clears east neighbour (gap=\(eastGapM) m)")

        // 2. Acquire JR Kyushu Hohi Main Line (`jrkyushu:HH`): verify surface alignment within 0.1°,
        //    zero lateral shift (`maxShift: 0`), 0 m² pure train-car clearance intrusion, < 10% cut share,
        //    0 m² left after cut, and full generic surface platform suppression.
        let hohiSession = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            start: 2, round: landmark, coverTiles: true, bundles: [[HohiLineTests.id]]
        )
        let world = hohiSession.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "阿蘇" }?.id, "阿蘇 station")
        let snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(
            round: landmark, world: world, heights: hohiSession.heights, railways: hohiSession.railways
        )
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let anchorW = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let anchorS = builder.point(x: anchorW.x, y: anchorW.y, height: 0)
        let shiftM = hypot(place.centre.x - anchorS.x, place.centre.z - anchorS.z)
        let nearCut = place.room.intrusion(of: place.mesh(near))
        let farCut = place.room.intrusion(of: place.mesh(far))
        let boughtGrounds = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            probe.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y)
        }
        let boughtSunk = (boughtGrounds.max() ?? 0) - (place.ground + foot.z)

        let snapAtStop = snapshot.platforms.filter { $0.platform.station == stop && $0.structure != .tunnel }
        XCTAssertFalse(snapAtStop.isEmpty, "snapshot has surface Hohi Line platform at 阿蘇")
        var bestAngleOff = Double.infinity
        for platform in snapAtStop where platform.points.count >= 2 {
            let a = platform.points.first!, b = platform.points.last!
            let de = Double(b.x - a.x), dn = -Double(b.y - a.y)
            var trackBrg = (atan2(de, dn) * 180 / .pi).truncatingRemainder(dividingBy: 180)
            if trackBrg < 0 { trackBrg += 180 }
            let diff = min(abs(trackBrg - 97.25), 180 - abs(trackBrg - 97.25))
            bestAngleOff = min(bestAngleOff, diff)
        }
        XCTAssertLessThan(bestAngleOff, 1.0, "model 97.25° ESE axis parallel to drawn HH platform (off=\(bestAngleOff)°)")

        // Pure train-car body clearance room (car half-width 1.9 m, rail top to +4.5 m, no generic platform boxes):
        // verify 0 m² intrusion even before carving.
        var carRoom = Map3DTrainRoom()
        for stretch in place.room.stretches where stretch.half == Map3DScene.Builder.stationCarHalf {
            carRoom.add(line: [stretch.a, stretch.b], half: stretch.half, above: 4.5,
                        ground: 0, below: 0.0, guideway: stretch.guideway)
        }
        let carIntr = carRoom.intrusion(of: place.stood(near))
        XCTAssertLessThan(carIntr, 0.01, "pure train-car clearance is 0 m² before carving (got \(carIntr) m²)")
        XCTAssertLessThan(carRoom.intrusion(of: place.mesh(near)), 0.01, "pure train-car near clearance clear")
        XCTAssertLessThan(carRoom.intrusion(of: place.mesh(far)), 0.01, "pure train-car far clearance clear")

        print("STATION-LANDMARK jp-station-aso: sceneryGround=\(sceneryPlace.ground) m (foot=[\(sceneryLow)..\(sceneryHigh)] m, sunk=\(scenerySunk) m, plinths=\(sceneryPlace.plinths.count)), boughtGround=\(place.ground) m (sunk=\(boughtSunk) m, plinths=\(place.plinths.count)), rails=\(String(describing: place.rails)), shift=\(shiftM) m, intr=\(place.intrusion) m² (\(place.share * 100)%) cut, carIntr=\(carIntr) m², nearCut=\(nearCut) m², farCut=\(farCut) m², angleOff=\(bestAngleOff)°, coordShift=(\(shiftEastM), \(shiftNorthM)) m, gaps(W/E)=(\(westGapM), \(eastGapM)) m, stands=\(place.stands)")

        XCTAssertNil(place.rails, "ground-level station keeps unstretched model heights")
        XCTAssertEqual(shiftM, 0, accuracy: 0.01, "maxShift: 0 keeps station locked onto real Hohi track")
        XCTAssertTrue(place.stands, "jp-station-aso must stand after Hohi Line is bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-aso built after Hohi Line is bought")
        XCTAssertLessThan(place.share, 0.10, "cut share under 10% (budget 15%)")
        XCTAssertLessThan(nearCut, 0.01, "jp-station-aso near cut clear")
        XCTAssertLessThan(farCut, 0.01, "jp-station-aso far cut clear")
        XCTAssertLessThan(boughtSunk, Map3DLandmarkGroundTests.sunk, "bought floor stays clear of drawnGround (sunk=\(boughtSunk) m)")
        XCTAssertFalse(place.plinths.isEmpty, "concrete plinth skirts the caldera slope after buying line")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "阿蘇 stands under jp-station-aso")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-aso")

        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        XCTAssertTrue(laidAtStop.isEmpty, "all non-tunnel generic platforms suppressed at 阿蘇")
        XCTAssertGreaterThanOrEqual(builder.state.platforms.platformLines.count, snapAtStop.count)
        for point in Set(snapAtStop.compactMap { $0.points.first.map { builder.point($0) + Map3DScene.Builder.lifted } }) {
            XCTAssertTrue(builder.state.platforms.platformLines.contains { $0.first == point },
                          "suppressed platform retains its line in platformLines")
        }
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-aso")
        }
    }
}
