import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1780: JR Miyazaki Airport Station (`jp-station-miyazaki-airport`)
/// on Kyushu's (`fukuoka`, Miyazaki Prefecture) map — elevated stub-end
/// terminus (`NS30`) of JR Kyushu's Nippo Main Line south (`jrkyushu:NS`) with
/// a sweeping 20.4° south-leaning east sail, enclosed stair/escalator hall,
/// curved twin-band windbreak glazing, concrete slope plinth, and Miyazaki
/// Airport terminal (`way/171972290`) clearance.
@MainActor
final class Map3DMiyazakiAirportStationTests: XCTestCase {
    static let miyazakiAirport = Map3DMiyazakiAirportStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Registration metadata, near/far triangle counts, rotated outer bounds,
    /// local 96.4° ESE axis dimensions, curved elevated west-open/east-closed
    /// clearance corridor (`X <= 60.00 m`, `Z in [7.25, 12.80 m]`), 10 distinct
    /// `Map3DPalette` slots, concrete slope plinth, and vertical-only
    /// `paneSky` + `commPanelGlass` glazing.
    func testRegistrationAndModels() throws {
        let landmark = Self.miyazakiAirport
        XCTAssertEqual(landmark.id, "jp-station-miyazaki-airport")
        XCTAssertEqual(landmark.map, "fukuoka")
        XCTAssertEqual(landmark.latitude, 31.8724699, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 131.4400186, accuracy: 1e-7)
        XCTAssertEqual(landmark.palette.count, 10)
        XCTAssertEqual(Set(landmark.palette).count, 10, "all 10 palette slots are pairwise distinct")
        XCTAssertEqual(landmark.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.concreteWalls[2],
            Map3DPalette.concrete,
            Map3DPalette.mtrSilver,
            Map3DPalette.roofSlate,
            Map3DPalette.tymetroDark,
            Map3DPalette.trimBlue,
            Map3DPalette.portal,
            Map3DPalette.paneSky,
            Map3DPalette.commPanelGlass,
        ])
        XCTAssertEqual(landmark.glass, [8, 9])
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.plinth, Map3DPalette.concrete)
        XCTAssertEqual(landmark.station?.railHeight, 7.9)
        XCTAssertEqual(landmark.station?.suppressesPlatforms, Map3DStationLandmark.PlatformSuppression.none)
        XCTAssertNotNil(Map3DLandmarkRegistry.registration(landmark.id))

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 2_884)
        XCTAssertEqual(far.indices.count / 3, 1_200)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far model under 50% of near")

        // Verify rotated outer bounds & local 96.4° ESE axis dimensions
        // (118.00 × 21.00 × 16.00 m, `--centre` shifted by (-24.06 m east, +3.59 m north)),
        // plus elevated west-open/east-closed clearance corridor along the curved track axis.
        let bearing = 96.4 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_B (96.4° ESE) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_B (6.4° NNE) in (east, north)
        let shiftE: Float = 24.06, shiftN: Float = -3.59             // undo `--centre` shift back to studio origin
        let align: [(Float, Float)] = [
            (-35, -1.43), (-27.5, -1.98), (-8.2, -2.6), (9.4, -2.53),
            (26.1, -1.41), (44.4, 0.26), (61, 2.76),
        ]
        func centreY(_ x: Float) -> Float {
            for ((a, y0), (b, y1)) in zip(align, align.dropFirst()) where x <= b {
                return y0 + (y1 - y0) * (x - a) / (b - a)
            }
            return align.last!.1
        }
        for model in [near, far] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let name = model.full ? "near" : "far"
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), 16.00, accuracy: 0.02, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 119.33, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 23.86, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 10 palette slots")

            let localX = model.vertices.map { ($0.x + shiftE) * ux + ($0.y + shiftN) * uy }
            let localY = model.vertices.map { ($0.x + shiftE) * vx + ($0.y + shiftN) * vy }
            XCTAssertEqual(try XCTUnwrap(localX.min()), -35.00, accuracy: 0.05, "\(name) local X min")
            XCTAssertEqual(try XCTUnwrap(localX.max()), 83.00, accuracy: 0.05, "\(name) local X max")
            XCTAssertEqual(try XCTUnwrap(localY.min()), -8.50, accuracy: 0.05, "\(name) local Y min")
            XCTAssertEqual(try XCTUnwrap(localY.max()), 12.50, accuracy: 0.05, "\(name) local Y max")

            // Open west, closed east at X = 60.01 m; clearance Z in [7.25, 12.80 m], half-width 5.50 m.
            let insideCorridor = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return lx >= -35.0 && lx <= 59.98 && abs(ly - centreY(lx)) < 5.45 && v.z > 7.25 && v.z < 12.80
            }
            XCTAssertTrue(insideCorridor.isEmpty, "\(name): \(insideCorridor.count) vertices inside elevated approach corridor")

            let endGlazing = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                return v.color == Map3DPalette.paneSky && lx >= 59.98 && lx <= 60.25 && v.z >= 8.0 && v.z <= 11.7
            }
            XCTAssertFalse(endGlazing.isEmpty, "\(name) has closed east terminal glazing at X = 60.01 m")

            let deckInside = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return lx >= -35.0 && lx <= 59.98 && abs(ly - centreY(lx)) < 5.45 && v.z <= 7.25 && v.z >= 5.0
            }
            XCTAssertLessThanOrEqual(try XCTUnwrap(deckInside.map(\.z).max()), 7.21, "\(name) track deck <= 7.20 m")
        }

        // Only vertical `paneSky` and `commPanelGlass` faces receive `curtainGlass`.
        let curtain = near.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
        XCTAssertFalse(curtain.isEmpty)
        XCTAssertEqual(Set(curtain.map(\.color)), [Map3DPalette.paneSky, Map3DPalette.commPanelGlass])
        XCTAssertTrue(curtain.allSatisfy { abs($0.nz) < 0.7 }, "curtainGlass applies only to vertical glazing")
    }

    /// Stands as scenery on Miyazaki's real airport terrain (with concrete
    /// slope plinth keeping sunk < 0.1 m across the 1.03 m apron slope) before
    /// any line is bought, preserves Miyazaki Airport terminal (`way/171972290`)
    /// and all surrounding OSM buildings with >= 5.5 m terminal gap, aligns its
    /// curved west approach tangent (`100.594°`) within 1° of `jrkyushu:NS`
    /// elevated terminus platforms and its `railHeight: 7.9` deck onto the
    /// drawn viaduct (`4.90%` cut share << 15%, `0.00 m²` left after cut), and
    /// suppresses the generic station house and kit canopy while keeping the
    /// elevated terminus platforms laid (`suppressesPlatforms: .none`).
    func testStandsOverNippoSouthAndClearsAirportTerminal() throws {
        let landmark = Self.miyazakiAirport
        let near = landmark.model(full: true)
        let session = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            start: 7, round: landmark, coverTiles: true, bundles: []
        )
        let frame0 = try XCTUnwrap(RealWorldFrame(world: session.world))

        // Exact RealWorldFrame `--centre` inverse offset from studio origin (31.8725025, 131.4397613).
        let studioOrigin = frame0.worldPosition(latitude: 31.8725025, longitude: 131.4397613)
        let anchorWorld = frame0.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let dEastM = (anchorWorld.x - studioOrigin.x) / Self.metre
        let dNorthM = -(anchorWorld.y - studioOrigin.y) / Self.metre
        XCTAssertEqual(dEastM, 24.06, accuracy: 0.005, "exact east centre compensation")
        XCTAssertEqual(dNorthM, -3.59, accuracy: 0.005, "exact north centre compensation")

        // 1. Scenery stand before buying lines + slope plinth ground fit + OSM building preservation.
        let (sceneryBuilder, sceneryBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: session.world, heights: session.heights, railways: session.railways
        )
        XCTAssertTrue(sceneryBuilt.contains(landmark.id), "jp-station-miyazaki-airport stands as scenery before lines are bought")
        var sceneryProbe = sceneryBuilder
        let sceneryPlace = sceneryProbe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame0)
        let foot = try XCTUnwrap(near.footOutline())
        let footGround = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            sceneryProbe.drawnGround(x: sceneryPlace.centre.x + $0.x, z: sceneryPlace.centre.z - $0.y)
        }
        let groundLow = try XCTUnwrap(footGround.min()), groundHigh = try XCTUnwrap(footGround.max())
        let sunk = groundHigh - (sceneryPlace.ground + foot.z)
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "plinthed floor stays clear of drawnGround (sunk=\(sunk) m)")
        XCTAssertFalse(sceneryPlace.plinths.isEmpty, "concrete slope plinth skirts the 1.03 m apron grade")

        let anchorScene = sceneryBuilder.point(x: anchorWorld.x, y: anchorWorld.y, height: 0)
        XCTAssertTrue(sceneryBuilder.underLandmark(anchorScene), "station centre is covered by landmark plan")

        let buildings = try FukuokaBuildingsTests.allBuildings(latitude: landmark.latitude, longitude: landmark.longitude, reach: 150)
        let bearingRad = 96.4 * Double.pi / 180
        let axE = sin(bearingRad), axN = cos(bearingRad)
        let sideE = sin(bearingRad - .pi / 2), sideN = cos(bearingRad - .pi / 2)
        var terminalFound = false
        var terminalGap = Double.infinity
        for building in buildings {
            guard let ring = building.rings.first, ring.count >= 3 else { continue }
            let pts = ring.map { sceneryBuilder.point(x: $0.x, y: $0.y, height: 0) }
            let midPt = pts.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(pts.count))
            XCTAssertFalse(sceneryBuilder.underLandmark(midPt), "nearby airport building is not falsely suppressed")
            XCTAssertFalse(sceneryBuilder.underLandmark(outline: pts), "nearby airport building outline stays intact")
            let localPts = ring.map { p -> (x: Double, y: Double) in
                let e = (p.x - studioOrigin.x) / Self.metre
                let n = -(p.y - studioOrigin.y) / Self.metre
                return (e * axE + n * axN, e * sideE + n * sideN)
            }
            let minX = localPts.map(\.x).min()!, maxX = localPts.map(\.x).max()!
            let minY = localPts.map(\.y).min()!
            // Miyazaki Airport main terminal (`way/171972290`) spans > 300 m along the apron north of the station.
            if minY > 13.0 && (maxX - minX) > 200.0 {
                terminalFound = true
                terminalGap = min(terminalGap, minY - 12.5)
            }
        }
        XCTAssertTrue(terminalFound, "expected OSM Miyazaki Airport terminal way/171972290 in fukuokaBuildings")
        XCTAssertGreaterThan(terminalGap, 5.5, "station north edge Y=+12.5 m clears airport terminal (gap=\(terminalGap) m)")

        // 2. Acquire Nippo Main Line (`jrkyushu:NP` + `jrkyushu:NS`) and verify elevated terminus integration.
        try TimetableCheckupAllBoughtTests.buyTogether([NippoLineTests.north, NippoLineTests.south], in: session)
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "宮崎機場" }?.id, "宮崎機場 station")
        let snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(
            round: landmark, world: world, heights: session.heights, railways: session.railways
        )
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let half = Map3DHongKongLandmark.body(of: near)
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-miyazaki-airport: Nippo Line south viaduct rails under it")
        let nearCut = place.room.intrusion(of: place.mesh(near))
        let farCut = place.room.intrusion(of: place.mesh(landmark.model(full: false)))

        // West approach tangent of the curved viaduct (`ALIGN` from X = -35 to -27.5):
        // 96.4° - atan((-1.98 - -1.43) / 7.5) = 100.594°.
        let approachBearing = 96.4 - atan2(-0.55, 7.5) * 180 / .pi
        var bestAngleOff = Double.infinity
        for platform in snapshot.platforms where platform.platform.station == stop && platform.structure == .elevated && platform.points.count >= 2 {
            let a = platform.points.first!, b = platform.points.last!
            let de = Double(b.x - a.x), dn = -Double(b.y - a.y)
            var trackBrg = (atan2(de, dn) * 180 / .pi).truncatingRemainder(dividingBy: 180)
            if trackBrg < 0 { trackBrg += 180 }
            let diff = min(abs(trackBrg - approachBearing), 180 - abs(trackBrg - approachBearing))
            bestAngleOff = min(bestAngleOff, diff)
        }
        XCTAssertLessThan(bestAngleOff, 1.0, "curved west approach axis parallel to drawn NS platforms (off=\(bestAngleOff)°)")

        // Nearby airport buildings also stay preserved after acquiring `jrkyushu:NS`.
        for building in buildings {
            guard let ring = building.rings.first, ring.count >= 3 else { continue }
            let pts = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let midPt = pts.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(pts.count))
            XCTAssertFalse(builder.underLandmark(midPt), "nearby airport building preserved after acquiring NS")
            XCTAssertFalse(builder.underLandmark(outline: pts), "nearby airport building outline preserved after acquiring NS")
        }

        print("STATION-LANDMARK jp-station-miyazaki-airport: ground=\(place.ground) m, footGround=[\(groundLow)..\(groundHigh)] m (sunk=\(sunk) m, plinths=\(place.plinths.count)), rails=\(String(describing: place.rails)), drawn=\(drawn) m, centre=\(place.centre), intrusion=\(place.intrusion) m² (\(place.share * 100)%) cut, nearCut=\(nearCut) m², farCut=\(farCut) m², approachOff=\(bestAngleOff)°, terminalGap=\(terminalGap) m, stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-miyazaki-airport must stand after NP+NS are bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-miyazaki-airport built after NP+NS are bought")
        XCTAssertLessThan(place.share, 0.06, "cut share well under 6% (budget 15%)")
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? 7.9), drawn, accuracy: 0.01, "aligned to NS viaduct rails")
        XCTAssertLessThan(nearCut, 0.01, "jp-station-miyazaki-airport near cut clear")
        XCTAssertLessThan(farCut, 0.01, "jp-station-miyazaki-airport far cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "宮崎機場 stands under jp-station-miyazaki-airport")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-miyazaki-airport")

        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        XCTAssertTrue(laidAtStop.contains { $0.structure == .elevated }, "elevated NS terminus platforms stay laid")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-miyazaki-airport")
        }
    }
}
