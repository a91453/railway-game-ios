import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1788: JR Hyugashi Station (`jp-station-hyugashi`) on Kyushu's
/// (`fukuoka`, Miyazaki Prefecture) map — elevated Nippo Main Line
/// (`jrkyushu:NS`, `NS20`) Miyazaki-cedar timber-ribbed through-station hall
/// with built-in island platform, east–west 1F free passage, and concrete
/// terrain plinth.
@MainActor
final class Map3DHyugashiStationTests: XCTestCase {
    static let hyugashi = Map3DHyugashiStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Registration metadata, near/far triangle counts, rotated outer bounds,
    /// local 0.2° N axis dimensions, elevated twin-track clearance slots,
    /// 1F east–west free passage clearance, 12 distinct `Map3DPalette` slots,
    /// vertical-only `paneSky` + `commPanelGlass` curtain/lobby glazing, and
    /// unlit horizontal ridge skylight.
    func testRegistrationAndModels() throws {
        let landmark = Self.hyugashi
        XCTAssertEqual(landmark.id, "jp-station-hyugashi")
        XCTAssertEqual(landmark.map, "fukuoka")
        XCTAssertEqual(landmark.latitude, 32.4257780, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 131.6280113, accuracy: 1e-7)
        XCTAssertEqual(landmark.palette.count, 12)
        XCTAssertEqual(Set(landmark.palette).count, 12, "all 12 palette slots are pairwise distinct")
        XCTAssertEqual(landmark.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.limestoneWarm,
            Map3DPalette.concrete,
            Map3DPalette.steel,
            Map3DPalette.washing[4],
            Map3DPalette.timber,
            Map3DPalette.counters[1],
            Map3DPalette.roofSlate,
            Map3DPalette.slateRoofTile,
            Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
            Map3DPalette.commPanelGlass,
        ])
        XCTAssertEqual(landmark.glass, [10, 11])
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.station?.railHeight, 7.0)
        XCTAssertEqual(landmark.station?.suppressesPlatforms, .all)
        XCTAssertEqual(landmark.plinth, Map3DPalette.concrete)
        XCTAssertNotNil(Map3DLandmarkRegistry.registration(landmark.id))

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 4_276)
        XCTAssertEqual(far.indices.count / 3, 1_716)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far model under 50% of near")

        // Verify rotated outer bounds & local 0.2° N axis dimensions
        // (122.27 × 36.00 × 14.80 m, `--centre` shifted by (+0.49 m east, +1.66 m north)),
        // elevated twin-track through slots (Y in [-7.65, -2.65] & [+2.65, +7.65], Z in [6.85, 12.60]),
        // and 1F east–west free passage clearance (X in [-29.9, -14.1], Z < 4.55).
        let bearing = 0.2 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_B (0.2° N) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_B (270.2° W) in (east, north)
        let shiftE: Float = 0.49, shiftN: Float = 1.66               // undo `--centre` shift back to GSI origin
        for model in [near, far] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let name = model.full ? "near" : "far"
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), 14.80, accuracy: 0.02, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 36.13, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 122.27, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 12 palette slots")

            let localX = model.vertices.map { ($0.x + shiftE) * ux + ($0.y + shiftN) * uy }
            let localY = model.vertices.map { ($0.x + shiftE) * vx + ($0.y + shiftN) * vy }
            XCTAssertEqual(try XCTUnwrap(localX.min()), -59.50, accuracy: 0.05, "\(name) local X min")
            XCTAssertEqual(try XCTUnwrap(localX.max()), 62.77, accuracy: 0.05, "\(name) local X max")
            XCTAssertEqual(try XCTUnwrap(localY.min()), -18.50, accuracy: 0.05, "\(name) local Y min")
            XCTAssertEqual(try XCTUnwrap(localY.max()), 17.50, accuracy: 0.05, "\(name) local Y max")

            // Twin track slots between island platform (|Y| <= 2.55) and side walls (|Y| >= 7.88) stay open.
            let insideTrackSlots = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return lx > -48.5 && lx < 62.0 && abs(ly) > 2.65 && abs(ly) < 7.65 && v.z > 6.85 && v.z < 12.60
            }
            XCTAssertTrue(insideTrackSlots.isEmpty, "\(name): \(insideTrackSlots.count) vertices inside twin track clearance slots")

            // 1F east–west free passage (X in [-29.9, -14.1]) stays clear below the 4.60 m cedar-slat soffit.
            let insidePassage = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                return lx > -29.8 && lx < -14.2 && v.z > 0.02 && v.z < 4.55
            }
            XCTAssertTrue(insidePassage.isEmpty, "\(name): \(insidePassage.count) vertices blocking 1F east–west free passage")
        }

        // Only strictly vertical `paneSky` and `commPanelGlass` curtain/lobby panes receive `curtainGlass`;
        // the horizontal central ridge skylight top (`paneSky`) and underside (`commPanelGlass`) stay plain.
        let curtain = near.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
        XCTAssertFalse(curtain.isEmpty)
        XCTAssertEqual(Set(curtain.map(\.color)), [Map3DPalette.paneSky, Map3DPalette.commPanelGlass])
        XCTAssertTrue(curtain.allSatisfy { abs($0.nz) < 0.7 }, "curtainGlass applies only to vertical glazing")

        let skylight = near.vertices.filter {
            $0.z > 14.0 && ($0.color == Map3DPalette.paneSky || $0.color == Map3DPalette.commPanelGlass)
        }
        XCTAssertFalse(skylight.isEmpty, "ridge skylight geometry exists above 14 m")
        XCTAssertTrue(skylight.allSatisfy { $0.layer == Map3DVertex.plain }, "horizontal ridge skylight must never glow at night")
    }

    /// Stands as scenery on Miyazaki's real ground (0 m sinking via concrete
    /// plinth) before any line is bought, replaces the OSM west station
    /// footprint while keeping neighbouring buildings intact, aligns its
    /// 7.0 m elevated rail deck onto JR Kyushu's Nippo Main Line
    /// (`jrkyushu:NS`, `NS20` — parallel within 1°, < 6% cut share, 0 m² left
    /// after cut), and suppresses generic station house, kit canopy, and
    /// non-tunnel platform slabs (`suppressesPlatforms: .all`) while
    /// retaining `platformLines` street exclusion.
    func testStandsOverNippoLineAndPreservesNeighbours() throws {
        let landmark = Self.hyugashi
        let near = landmark.model(full: true)
        let far = landmark.model(full: false)

        // 1. Scenery stand before lines are acquired + RealWorldFrame origin check + plinth ground fit + neighbour preservation.
        let scenerySession = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            start: 0, round: landmark, coverTiles: true, bundles: []
        )
        let frame0 = try XCTUnwrap(RealWorldFrame(world: scenerySession.world))
        let anchorWorld = frame0.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let origWorld = frame0.worldPosition(latitude: 32.4257630, longitude: 131.6280061)
        let shiftEastM = (anchorWorld.x - origWorld.x) / Self.metre
        let shiftNorthM = -(anchorWorld.y - origWorld.y) / Self.metre
        XCTAssertEqual(shiftEastM, 0.49, accuracy: 0.02, "registered longitude compensates +0.49 m --centre shift")
        XCTAssertEqual(shiftNorthM, 1.66, accuracy: 0.02, "registered latitude compensates +1.66 m --centre shift")

        let (sceneryBuilder, sceneryBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: scenerySession.world, heights: scenerySession.heights, railways: scenerySession.railways
        )
        XCTAssertTrue(sceneryBuilt.contains(landmark.id), "jp-station-hyugashi stands as scenery before lines are bought")
        var sceneryProbe = sceneryBuilder
        let sceneryPlace = sceneryProbe.stationLandmarkPlace(landmark, snapshot: scenerySession.world.railwaySnapshot(), frame: frame0)
        let foot = try XCTUnwrap(near.footOutline())
        let sceneryGrounds = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            sceneryProbe.drawnGround(x: sceneryPlace.centre.x + $0.x, z: sceneryPlace.centre.z - $0.y)
        }
        let sceneryLow = try XCTUnwrap(sceneryGrounds.min()), sceneryHigh = try XCTUnwrap(sceneryGrounds.max())
        let scenerySunk = sceneryHigh - (sceneryPlace.ground + foot.z)
        XCTAssertLessThan(scenerySunk, Map3DLandmarkGroundTests.sunk, "scenery floor clear of drawnGround (sunk=\(scenerySunk) m)")
        XCTAssertFalse(sceneryPlace.plinths.isEmpty, "concrete plinth skirts the gentle slope")

        let anchorScene = sceneryBuilder.point(x: anchorWorld.x, y: anchorWorld.y, height: 0)
        XCTAssertTrue(sceneryBuilder.underLandmark(anchorScene), "station centre is covered by landmark plan")

        let buildings = try FukuokaBuildingsTests.allBuildings(latitude: landmark.latitude, longitude: landmark.longitude, reach: 100)
        var westStationReplaced = false
        var southeastNeighbourFound = false
        var southeastGapM = Double.infinity
        for building in buildings {
            guard let ring = building.rings.first, ring.count >= 3 else { continue }
            let midE = (ring.reduce(0.0) { $0 + $1.x } / Double(ring.count) - origWorld.x) / Self.metre
            let midN = -(ring.reduce(0.0) { $0 + $1.y } / Double(ring.count) - origWorld.y) / Self.metre
            let pts = ring.map { sceneryBuilder.point(x: $0.x, y: $0.y, height: 0) }
            let midPt = pts.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(pts.count))
            if midE > -20 && midE < -8 && abs(midN) < 15 {
                // Existing OSM 1F west station footprint (`way/891737276`) is replaced by the landmark.
                westStationReplaced = sceneryBuilder.underLandmark(midPt)
            } else if midE > 25 && midE < 75 && midN > -70 && midN < -35 {
                // Neighbouring southeast building (`way/757068287`) stays preserved and clear.
                southeastNeighbourFound = true
                XCTAssertFalse(sceneryBuilder.underLandmark(midPt), "southeast neighbour is not falsely suppressed")
                XCTAssertFalse(sceneryBuilder.underLandmark(outline: pts), "southeast neighbour outline stays intact")
                let minE = ring.map { ($0.x - origWorld.x) / Self.metre }.min() ?? Double.infinity
                southeastGapM = min(southeastGapM, minE - 18.50)
            }
        }
        XCTAssertTrue(westStationReplaced, "OSM west station footprint is cleanly replaced by landmark")
        XCTAssertTrue(southeastNeighbourFound, "expected neighbouring southeast building in fukuokaBuildings")
        XCTAssertGreaterThan(southeastGapM, 2.0, "station east eaves clear southeast neighbour (gap=\(southeastGapM) m)")

        // 2. Acquire JR Kyushu Nippo Main Line (`jrkyushu:NP` + `jrkyushu:NS`, sold together).
        let session = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            start: 7, round: landmark, coverTiles: true,
            bundles: [[NippoLineTests.north, NippoLineTests.south]]
        )
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "日向市" }?.id, "日向市 station")
        let snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(
            round: landmark, world: world, heights: session.heights, railways: session.railways
        )
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let half = Map3DHongKongLandmark.body(of: near)
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-hyugashi: Nippo Line elevated rails under it")
        let nearCut = place.room.intrusion(of: place.mesh(near))
        let farCut = place.room.intrusion(of: place.mesh(far))
        let boughtGrounds = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            probe.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y)
        }
        let boughtSunk = (boughtGrounds.max() ?? 0) - (place.ground + foot.z)

        let snapAtStop = snapshot.platforms.filter { $0.platform.station == stop && $0.structure != .tunnel }
        XCTAssertFalse(snapAtStop.isEmpty, "snapshot has elevated Nippo Line platforms at 日向市")
        var bestAngleOff = Double.infinity
        for platform in snapAtStop where platform.points.count >= 2 {
            let a = platform.points.first!, b = platform.points.last!
            let de = Double(b.x - a.x), dn = -Double(b.y - a.y)
            var trackBrg = (atan2(de, dn) * 180 / .pi).truncatingRemainder(dividingBy: 180)
            if trackBrg < 0 { trackBrg += 180 }
            let diff = min(abs(trackBrg - 0.2), 180 - abs(trackBrg - 0.2))
            bestAngleOff = min(bestAngleOff, diff)
        }
        XCTAssertLessThan(bestAngleOff, 1.0, "model 0.2° axis parallel to drawn NS platforms (off=\(bestAngleOff)°)")

        print("STATION-LANDMARK jp-station-hyugashi: sceneryGround=\(sceneryPlace.ground) m (foot=[\(sceneryLow)..\(sceneryHigh)] m, sunk=\(scenerySunk) m, plinths=\(sceneryPlace.plinths.count)), boughtGround=\(place.ground) m (sunk=\(boughtSunk) m, plinths=\(place.plinths.count)), rails=\(String(describing: place.rails)), drawn=\(drawn) m, centre=\(place.centre), intrusion=\(place.intrusion) m² (\(place.share * 100)%) cut, nearCut=\(nearCut) m², farCut=\(farCut) m², angleOff=\(bestAngleOff)°, coordShift=(\(shiftEastM), \(shiftNorthM)) m, seGap=\(southeastGapM) m, stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-hyugashi must stand after NP+NS are bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-hyugashi built after NP+NS are bought")
        XCTAssertLessThan(place.share, 0.06, "cut share under 6% (budget 15%)")
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? 7.0), drawn, accuracy: 0.01, "aligned to Nippo Line viaduct rails")
        XCTAssertLessThan(nearCut, 0.01, "jp-station-hyugashi near cut clear")
        XCTAssertLessThan(farCut, 0.01, "jp-station-hyugashi far cut clear")
        XCTAssertLessThan(boughtSunk, Map3DLandmarkGroundTests.sunk, "bought floor stays clear of drawnGround (sunk=\(boughtSunk) m)")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "日向市 stands under jp-station-hyugashi")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-hyugashi")

        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        XCTAssertTrue(laidAtStop.isEmpty, "all non-tunnel generic platforms suppressed at 日向市")
        XCTAssertGreaterThanOrEqual(builder.state.platforms.platformLines.count, snapAtStop.count)
        for point in Set(snapAtStop.compactMap { $0.points.first.map { builder.point($0) + Map3DScene.Builder.lifted } }) {
            XCTAssertTrue(builder.state.platforms.platformLines.contains { $0.first == point },
                          "suppressed platform retains its line in platformLines")
        }
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-hyugashi")
        }
    }
}
