import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1789: JR Shin-Suizenji Station (`jp-station-shin-suizenji`) on
/// Kyushu's (`fukuoka`, Kumamoto City) map — elevated single-track Hohi Main
/// Line (`jrkyushu:HH`, `HH02`) through-station with cantilevered 2F concourse,
/// two-tone elevator tower, covered Route 57 transfer footbridge, and
/// symmetrical kinked tram staircase canopies clearing the ground Kumamoto
/// City Tram stop and neighbouring buildings.
@MainActor
final class Map3DShinSuizenjiStationTests: XCTestCase {
    static let shinSuizenji = Map3DShinSuizenjiStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Piecewise-linear GSI `RailCL[4]` + `RailCL[7]` Hohi Main Line elevated
    /// track centreline `y_c(x)` in local station metres.
    private static func trackCentreY(_ x: Float) -> Float {
        let pts: [(Float, Float)] = [
            (-105.77, -6.14),
            (-26.76, 0.01),
            (26.75, 0.00),
            (41.66, 0.27),
            (56.21, 0.55),
        ]
        if x <= pts[0].0 {
            let (x0, y0) = pts[0], (x1, y1) = pts[1]
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
        }
        for i in 0..<(pts.count - 1) {
            let (x0, y0) = pts[i], (x1, y1) = pts[i + 1]
            if x <= x1 { return y0 + (y1 - y0) * (x - x0) / (x1 - x0) }
        }
        let (x0, y0) = pts[pts.count - 2], (x1, y1) = pts[pts.count - 1]
        return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    }

    /// Registration metadata, near/far triangle counts, rotated outer bounds,
    /// local 44.7° NE axis dimensions, curved-plus-straight elevated single-track
    /// clearance envelope, clear-span Route 57 bridge and between-stairs tram
    /// clearance envelopes, 11 distinct `Map3DPalette` slots, and vertical-only
    /// `paneSky` + `commPanelGlass` curtain glazing (no roof skylights).
    func testRegistrationAndModels() throws {
        let landmark = Self.shinSuizenji
        XCTAssertEqual(landmark.id, "jp-station-shin-suizenji")
        XCTAssertEqual(landmark.map, "fukuoka")
        XCTAssertEqual(landmark.latitude, 32.7936176, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 130.7260850, accuracy: 1e-7)
        XCTAssertEqual(landmark.palette.count, 11)
        XCTAssertEqual(Set(landmark.palette).count, 11, "all 11 palette slots are pairwise distinct")
        XCTAssertEqual(landmark.palette, [
            Map3DPalette.tileWhite,
            Map3DPalette.concreteWalls[2],
            Map3DPalette.limestoneWarm,
            Map3DPalette.concrete,
            Map3DPalette.mtrSilver,
            Map3DPalette.steel,
            Map3DPalette.roofSlate,
            Map3DPalette.trackInsulator,
            Map3DPalette.tymetroDark,
            Map3DPalette.paneSky,
            Map3DPalette.commPanelGlass,
        ])
        XCTAssertEqual(landmark.glass, [9, 10])
        XCTAssertTrue(landmark.bandedGlass.isEmpty)
        XCTAssertEqual(landmark.station?.railHeight, 6.8)
        XCTAssertEqual(landmark.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(landmark.station?.maxShift, 0)
        XCTAssertNil(landmark.plinth)
        XCTAssertNotNil(Map3DLandmarkRegistry.registration(landmark.id))

        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 2_756)
        XCTAssertEqual(far.indices.count / 3, 1_172)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "far model under 50% of near")

        // Verify rotated outer bounds & local 44.7° NE axis dimensions
        // (113.00 × 24.00 × 12.60 m, `--centre` shifted by (+7.27 m east, -0.41 m north)),
        // elevated single-track clearance slot along `y_c(x)` (|Y - y_c(X)| <= 2.40, Z in [6.65, 12.15]),
        // clear-span Suizenji-Ekidori underpass (X in [36.0, 58.0], Y in [-4.5, +3.8], Z in [0.02, 5.00]),
        // and between-stairs tram corridor (X in [47.8, 54.2], Y in [-20.0, -4.5], Z in [0.02, 4.60]).
        let bearing = 44.7 * Float.pi / 180
        let ux = sin(bearing), uy = cos(bearing)                    // +X_B (44.7° NE) in (east, north)
        let vx = sin(bearing - .pi / 2), vy = cos(bearing - .pi / 2) // +Y_B (314.7° NW) in (east, north)
        let shiftE: Float = 7.27, shiftN: Float = -0.41              // undo `--centre` shift back to GSI origin
        for model in [near, far] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let name = model.full ? "near" : "far"
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), 12.60, accuracy: 0.02, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 93.75, accuracy: 0.05, "\(name) east span")
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 88.74, accuracy: 0.05, "\(name) north span")
            XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.05, "\(name) centred east")
            XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.05, "\(name) centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(name) uses all 11 palette slots")

            let localX = model.vertices.map { ($0.x + shiftE) * ux + ($0.y + shiftN) * uy }
            let localY = model.vertices.map { ($0.x + shiftE) * vx + ($0.y + shiftN) * vy }
            XCTAssertEqual(try XCTUnwrap(localX.min()), -55.00, accuracy: 0.05, "\(name) local X min")
            XCTAssertEqual(try XCTUnwrap(localX.max()), 58.00, accuracy: 0.05, "\(name) local X max")
            XCTAssertEqual(try XCTUnwrap(localY.min()), -20.00, accuracy: 0.05, "\(name) local Y min")
            XCTAssertEqual(try XCTUnwrap(localY.max()), 4.00, accuracy: 0.05, "\(name) local Y max")

            // Full-length elevated single-track clearance along `y_c(x)`.
            let insideRailSlot = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return lx > -54.9 && lx < 57.9 && abs(ly - Self.trackCentreY(lx)) < 2.40 && v.z > 6.65 && v.z < 12.15
            }
            XCTAssertTrue(insideRailSlot.isEmpty, "\(name): \(insideRailSlot.count) vertices inside elevated track clearance")

            // Clear-span road & tram underpass under east viaduct bridge (zero piers in X in [36.0, 58.0]).
            let insideBridgeUnderpass = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return lx > 36.0 && lx < 58.0 && ly > -4.5 && ly < 3.8 && v.z > 0.02 && v.z < 5.00
            }
            XCTAssertTrue(insideBridgeUnderpass.isEmpty, "\(name): \(insideBridgeUnderpass.count) vertices inside bridge underpass")

            // Open tram corridor between symmetrical west (X <= 47.50) and east (X >= 54.50) tram stairs.
            let insideTramGap = model.vertices.filter { v in
                let lx = (v.x + shiftE) * ux + (v.y + shiftN) * uy
                let ly = (v.x + shiftE) * vx + (v.y + shiftN) * vy
                return lx > 47.8 && lx < 54.2 && ly > -20.0 && ly < -4.5 && v.z > 0.02 && v.z < 4.60
            }
            XCTAssertTrue(insideTramGap.isEmpty, "\(name): \(insideTramGap.count) vertices blocking between-stairs tram corridor")
        }

        // Only strictly vertical `paneSky` and `commPanelGlass` panes receive `curtainGlass`;
        // horizontal glass caps and all roof/canopy faces stay plain (no roof skylights exist).
        let curtain = near.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
        XCTAssertFalse(curtain.isEmpty)
        XCTAssertEqual(Set(curtain.map(\.color)), [Map3DPalette.paneSky, Map3DPalette.commPanelGlass])
        XCTAssertTrue(curtain.allSatisfy { abs($0.nz) < 0.7 }, "curtainGlass applies only to vertical glazing")

        let roofFaces = near.vertices.filter { $0.z > 11.9 && abs($0.nz) >= 0.7 }
        XCTAssertFalse(roofFaces.isEmpty)
        XCTAssertTrue(roofFaces.allSatisfy { $0.layer == Map3DVertex.plain }, "no roof skylight glows at night")
    }

    /// Stands as scenery on Kumamoto's flat ground (sunk ~0.15 m < 0.50 m, no
    /// plinth needed) before any line is bought, replaces both real OSM station
    /// footprints (`way/410487212` 2F station/elevator tower and `way/682900732`
    /// elevated platform canopy) while keeping NW/SE/NE neighbouring buildings
    /// intact, locks onto the GSI `RailCL[4]` elevated Hohi Main Line track
    /// (`maxShift: 0`, zero lateral shift, straight viaduct parallel within 1°,
    /// `railHeight: 6.8` flush under rails, < 3% Hohi-only cut share), and
    /// coexists cleanly with the Kumamoto City Tram crossing below (0 m²
    /// viaduct bridge cut over the tram, < 6% combined cut share, 0 m² left
    /// after cut, ground tram stop `新水前寺站前` preserved intact).
    func testStandsOverHohiLineAndTramCrossingAndPreservesNeighbours() throws {
        let landmark = Self.shinSuizenji
        let near = landmark.model(full: true)
        let far = landmark.model(full: false)

        // 1. Scenery stand before lines are acquired + RealWorldFrame compensation + ground fit + OSM footprints/neighbours.
        let scenerySession = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            start: 2, round: landmark, coverTiles: true, bundles: []
        )
        let frame0 = try XCTUnwrap(RealWorldFrame(world: scenerySession.world))
        let anchorWorld = frame0.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let gsiWorld = frame0.worldPosition(latitude: 32.7936213, longitude: 130.7260073)
        let shiftEastM = (anchorWorld.x - gsiWorld.x) / Self.metre
        let shiftNorthM = -(anchorWorld.y - gsiWorld.y) / Self.metre
        XCTAssertEqual(shiftEastM, 7.27, accuracy: 0.02, "registered longitude compensates +7.27 m --centre shift")
        XCTAssertEqual(shiftNorthM, -0.41, accuracy: 0.02, "registered latitude compensates -0.41 m --centre shift")

        let (sceneryBuilder, sceneryBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: scenerySession.world, heights: scenerySession.heights, railways: scenerySession.railways
        )
        XCTAssertTrue(sceneryBuilt.contains(landmark.id), "jp-station-shin-suizenji stands as scenery before lines are bought")
        var sceneryProbe = sceneryBuilder
        let sceneryPlace = sceneryProbe.stationLandmarkPlace(landmark, snapshot: scenerySession.world.railwaySnapshot(), frame: frame0)
        let foot = try XCTUnwrap(near.footOutline())
        let sceneryGrounds = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            sceneryProbe.drawnGround(x: sceneryPlace.centre.x + $0.x, z: sceneryPlace.centre.z - $0.y)
        }
        let sceneryLow = try XCTUnwrap(sceneryGrounds.min()), sceneryHigh = try XCTUnwrap(sceneryGrounds.max())
        let scenerySunk = sceneryHigh - (sceneryPlace.ground + foot.z)
        XCTAssertLessThan(scenerySunk, Map3DLandmarkGroundTests.sunk, "scenery floor clear of drawnGround (sunk=\(scenerySunk) m)")
        XCTAssertTrue(sceneryPlace.plinths.isEmpty, "flat Kumamoto ground (< 0.16 m slope) needs no plinth")

        let anchorScene = sceneryBuilder.point(x: anchorWorld.x, y: anchorWorld.y, height: 0)
        XCTAssertTrue(sceneryBuilder.underLandmark(anchorScene), "station centre is covered by landmark plan")

        let brg = 44.7 * Double.pi / 180
        let ux = sin(brg), uy = cos(brg)
        let vx = sin(brg - .pi / 2), vy = cos(brg - .pi / 2)
        let buildings = try FukuokaBuildingsTests.allBuildings(latitude: 32.7936213, longitude: 130.7260073, reach: 120)
        var station2FReplaced = false
        var stationPlatformReplaced = false
        var nwNeighboursPreserved = 0
        var seNeighbourPreserved = false
        var neNeighboursPreserved = 0
        var nwMinGapM = Double.infinity
        var seMinGapM = Double.infinity
        var neMinGapM = Double.infinity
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
            if minX > -1 && maxX < 32 && minY > -20 && maxY < -4 {
                // OSM 2F station building & elevator tower (`way/410487212`).
                station2FReplaced = sceneryBuilder.underLandmark(midPt) && sceneryBuilder.underLandmark(outline: pts)
            } else if minX < -50 && maxX > 20 && minY > -10 && maxY < 0 {
                // OSM JR elevated platform canopy (`way/682900732`).
                stationPlatformReplaced = sceneryBuilder.underLandmark(midPt) && sceneryBuilder.underLandmark(outline: pts)
            } else if minX > -60 && maxX < -20 && minY > 8 && maxY < 32 {
                // NW neighbours (`way/411403114` and `GSI BldA[238]`).
                nwNeighboursPreserved += 1
                XCTAssertFalse(sceneryBuilder.underLandmark(midPt), "NW neighbour mid stays intact")
                XCTAssertFalse(sceneryBuilder.underLandmark(outline: pts), "NW neighbour outline stays intact")
                nwMinGapM = min(nwMinGapM, minY - 4.00)
            } else if minX > 5 && maxX < 36 && minY > -35 && maxY < -23 {
                // SE neighbour (`way/411403032`).
                seNeighbourPreserved = true
                XCTAssertFalse(sceneryBuilder.underLandmark(midPt), "SE neighbour mid stays intact")
                XCTAssertFalse(sceneryBuilder.underLandmark(outline: pts), "SE neighbour outline stays intact")
                seMinGapM = min(seMinGapM, -20.00 - maxY)
            } else if minX > 64 && maxX < 85 && minY > -20 && maxY < 28 {
                // NE neighbours (`way/410747724` and `way/982241217`).
                neNeighboursPreserved += 1
                XCTAssertFalse(sceneryBuilder.underLandmark(midPt), "NE neighbour mid stays intact")
                XCTAssertFalse(sceneryBuilder.underLandmark(outline: pts), "NE neighbour outline stays intact")
                neMinGapM = min(neMinGapM, minX - 58.00)
            }
        }
        XCTAssertTrue(station2FReplaced, "OSM 2F station/elevator footprint (way/410487212) replaced")
        XCTAssertTrue(stationPlatformReplaced, "OSM elevated platform footprint (way/682900732) replaced")
        XCTAssertGreaterThanOrEqual(nwNeighboursPreserved, 2, "expected NW neighbours in fukuokaBuildings")
        XCTAssertTrue(seNeighbourPreserved, "expected SE neighbour way/411403032 in fukuokaBuildings")
        XCTAssertGreaterThanOrEqual(neNeighboursPreserved, 2, "expected NE neighbours in fukuokaBuildings")
        XCTAssertGreaterThan(nwMinGapM, 5.0, "NW wall Y=+4.00 m clears NW neighbours (gap=\(nwMinGapM) m)")
        XCTAssertGreaterThan(seMinGapM, 4.5, "south limit Y=-20.00 m clears SE neighbour (gap=\(seMinGapM) m)")
        XCTAssertGreaterThan(neMinGapM, 7.5, "east end X=+58.00 m clears NE neighbours (gap=\(neMinGapM) m)")

        // 1b. Acquire Kumamoto City Tram (`kumamotocity:A` + `B`) alone before Hohi Line is bought:
        //     surface tram rails sit < 50% of `railHeight: 6.8` above ground, so the station stays unstretched
        //     (`rails == nil`) at its exact GSI position (`shift == 0 m`), stands cleanly (< 6% cut), and
        //     leaves ground tram stop `新水前寺站前` intact.
        try TimetableCheckupAllBoughtTests.buyTogether([KumamotoTramTests.a, KumamotoTramTests.b], in: scenerySession)
        let tramOnlyWorld = scenerySession.world
        let tramOnlySnapshot = tramOnlyWorld.railwaySnapshot()
        let (tramOnlyBuilder, tramOnlyBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: tramOnlyWorld, heights: scenerySession.heights, railways: scenerySession.railways
        )
        let tramOnlyFrame = try XCTUnwrap(RealWorldFrame(world: tramOnlyWorld))
        var tramOnlyProbe = tramOnlyBuilder
        let tramOnlyPlace = tramOnlyProbe.stationLandmarkPlace(landmark, snapshot: tramOnlySnapshot, frame: tramOnlyFrame)
        let tramOnlyAnchorW = tramOnlyFrame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let tramOnlyAnchorS = tramOnlyBuilder.point(x: tramOnlyAnchorW.x, y: tramOnlyAnchorW.y, height: 0)
        let tramOnlyShiftM = hypot(tramOnlyPlace.centre.x - tramOnlyAnchorS.x, tramOnlyPlace.centre.z - tramOnlyAnchorS.z)
        XCTAssertNil(tramOnlyPlace.rails, "surface tram rails do not pull elevated railHeight 6.8 down")
        XCTAssertEqual(tramOnlyShiftM, 0, accuracy: 0.01, "maxShift: 0 keeps station locked when only tram is bought")
        XCTAssertTrue(tramOnlyPlace.stands, "jp-station-shin-suizenji stands when only Kumamoto City Tram is bought (share=\(tramOnlyPlace.share))")
        XCTAssertTrue(tramOnlyBuilt.contains(landmark.id), "jp-station-shin-suizenji built when only tram is bought")
        XCTAssertLessThan(tramOnlyPlace.share, 0.06, "tram-only cut share under 6% (budget 15%)")
        XCTAssertLessThan(tramOnlyPlace.room.intrusion(of: tramOnlyPlace.mesh(near)), 0.01, "tram-only near cut clear")
        XCTAssertLessThan(tramOnlyPlace.room.intrusion(of: tramOnlyPlace.mesh(far)), 0.01, "tram-only far cut clear")

        // 2. Acquire Hohi Main Line (`jrkyushu:HH`) alone: verify straight viaduct bearing parallel to 44.7° (< 1°),
        //    zero lateral shift (`maxShift: 0`), railHeight 6.8 aligned to drawn viaduct rails, < 3% cut share,
        //    and 0 m² left after carving.
        let hohiSession = try Map3DStationLandmarksTests.fukuokaSessionBuying(
            start: 2, round: landmark, coverTiles: true, bundles: [[HohiLineTests.id]]
        )
        let hohiWorld = hohiSession.world
        let hohiSnapshot = hohiWorld.railwaySnapshot()
        let (hohiBuilder, hohiBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: hohiWorld, heights: hohiSession.heights, railways: hohiSession.railways
        )
        let hohiFrame = try XCTUnwrap(RealWorldFrame(world: hohiWorld))
        var hohiProbe = hohiBuilder
        let hohiPlace = hohiProbe.stationLandmarkPlace(landmark, snapshot: hohiSnapshot, frame: hohiFrame)
        let hohiAnchorWorld = hohiFrame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let hohiAnchorScene = hohiBuilder.point(x: hohiAnchorWorld.x, y: hohiAnchorWorld.y, height: 0)
        let hohiShiftM = hypot(hohiPlace.centre.x - hohiAnchorScene.x, hohiPlace.centre.z - hohiAnchorScene.z)
        let half = Map3DHongKongLandmark.body(of: near)
        let hohiDrawn = try XCTUnwrap(hohiPlace.room.railHeight(near: hohiPlace.centre, within: max(half.x, half.y)),
                                      "jp-station-shin-suizenji: Hohi Line elevated rails under it")
        let hohiNearCut = hohiPlace.room.intrusion(of: hohiPlace.mesh(near))
        let hohiFarCut = hohiPlace.room.intrusion(of: hohiPlace.mesh(far))

        // Measure drawn Hohi Line viaduct bearing on straight east section (X in [0, +60]).
        let hohiGsiW = hohiFrame.worldPosition(latitude: 32.7936213, longitude: 130.7260073)
        var bestAngleOff = Double.infinity
        for (_, spans) in zip(hohiSnapshot.edges, hohiBuilder.shared.samples(of: hohiSnapshot).edges) {
            for span in spans where span.kind == .viaduct && span.line.count >= 2 {
                for (a, b) in zip(span.line, span.line.dropFirst()) {
                    let ae = (Double(a.x) - hohiGsiW.x) / Self.metre, an = -(Double(a.y) - hohiGsiW.y) / Self.metre
                    let be = (Double(b.x) - hohiGsiW.x) / Self.metre, bn = -(Double(b.y) - hohiGsiW.y) / Self.metre
                    let midX = ((ae + be) / 2) * ux + ((an + bn) / 2) * uy
                    let midY = ((ae + be) / 2) * vx + ((an + bn) / 2) * vy
                    guard midX > 0 && midX < 58 && abs(midY) < 5 else { continue }
                    var segBrg = (atan2(be - ae, bn - an) * 180 / .pi).truncatingRemainder(dividingBy: 180)
                    if segBrg < 0 { segBrg += 180 }
                    let diff = min(abs(segBrg - 44.7), 180 - abs(segBrg - 44.7))
                    bestAngleOff = min(bestAngleOff, diff)
                }
            }
        }
        XCTAssertLessThan(bestAngleOff, 1.0, "model 44.7° NE axis parallel to drawn Hohi viaduct (off=\(bestAngleOff)°)")
        XCTAssertEqual(hohiShiftM, 0, accuracy: 0.01, "maxShift: 0 keeps station locked onto real Hohi track")
        XCTAssertTrue(hohiPlace.stands, "jp-station-shin-suizenji stands after Hohi Line is bought (share=\(hohiPlace.share))")
        XCTAssertTrue(hohiBuilt.contains(landmark.id), "jp-station-shin-suizenji built after Hohi Line is bought")
        XCTAssertLessThan(hohiPlace.share, 0.03, "Hohi-only cut share under 3% (budget 15%)")
        XCTAssertEqual(hohiPlace.ground + (hohiPlace.rails?.drawn ?? 6.8), hohiDrawn, accuracy: 0.01, "aligned to Hohi viaduct rails")
        XCTAssertLessThan(hohiNearCut, 0.01, "Hohi-only near cut clear")
        XCTAssertLessThan(hohiFarCut, 0.01, "Hohi-only far cut clear")

        // Pure train-car body clearance room (car half-width 1.9 m, rail top to +4.5 m, no platform boxes):
        // verify uncarved car-body intrusion stays strictly inside full stationRoom cut and carved near & far
        // leave 0 m² in the pure car envelope.
        var hohiCarRoom = Map3DTrainRoom()
        for stretch in hohiPlace.room.stretches where stretch.half == Map3DScene.Builder.stationCarHalf {
            hohiCarRoom.add(line: [stretch.a, stretch.b], half: stretch.half, above: 4.5,
                            ground: 0, below: 0.0, guideway: stretch.guideway)
        }
        let hohiCarIntr = hohiCarRoom.intrusion(of: hohiPlace.stood(near))
        XCTAssertLessThan(hohiCarIntr, hohiPlace.intrusion, "car-body envelope stays inside full stationRoom cut")
        XCTAssertLessThan(hohiCarRoom.intrusion(of: hohiPlace.mesh(near)), 0.01, "pure car-body near clearance clear after carving")
        XCTAssertLessThan(hohiCarRoom.intrusion(of: hohiPlace.mesh(far)), 0.01, "pure car-body far clearance clear after carving")

        // 3. Acquire Kumamoto City Tram (`kumamotocity:A` + `B`) alongside Hohi Line:
        //    verify zero lateral shift, 0 m² cut to the elevated concrete bridge girder over the tram,
        //    < 6% combined cut share, 0 m² left after cut, and ground tram stop `新水前寺站前` preserved intact.
        try TimetableCheckupAllBoughtTests.buyTogether([KumamotoTramTests.a, KumamotoTramTests.b], in: hohiSession)
        let bothWorld = hohiSession.world
        let bothSnapshot = bothWorld.railwaySnapshot()
        let (bothBuilder, bothBuilt) = try Map3DStationLandmarksTests.built(
            round: landmark, world: bothWorld, heights: hohiSession.heights, railways: hohiSession.railways
        )
        let bothFrame = try XCTUnwrap(RealWorldFrame(world: bothWorld))
        var bothProbe = bothBuilder
        let bothPlace = bothProbe.stationLandmarkPlace(landmark, snapshot: bothSnapshot, frame: bothFrame)
        let bothAnchorWorld = bothFrame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let bothAnchorScene = bothBuilder.point(x: bothAnchorWorld.x, y: bothAnchorWorld.y, height: 0)
        let bothShiftM = hypot(bothPlace.centre.x - bothAnchorScene.x, bothPlace.centre.z - bothAnchorScene.z)
        let bothNearCut = bothPlace.room.intrusion(of: bothPlace.mesh(near))
        let bothFarCut = bothPlace.room.intrusion(of: bothPlace.mesh(far))
        let bothGrounds = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            bothProbe.drawnGround(x: bothPlace.centre.x + $0.x, z: bothPlace.centre.z - $0.y)
        }
        let bothSunk = (bothGrounds.max() ?? 0) - (bothPlace.ground + foot.z)

        // Verify ground Kumamoto City Tram stop `新水前寺站前` stays laid and well clear south of Y = -20.00 m.
        let tramStop = try XCTUnwrap(bothWorld.stations.first { $0.name == "新水前寺站前" }?.id, "新水前寺站前 tram stop")
        XCTAssertFalse(bothBuilder.state.stations.underStationLandmarks.contains(tramStop), "ground tram stop not covered")
        let tramLaid = bothBuilder.state.platforms.laidPlatforms.filter { $0.station == tramStop }
        XCTAssertEqual(tramLaid.count, 2, "both surface tram platforms at 新水前寺站前 stay laid")
        XCTAssertTrue(tramLaid.allSatisfy { $0.structure == .surface })
        let bothGsiW = bothFrame.worldPosition(latitude: 32.7936213, longitude: 130.7260073)
        let tramPlatMaxY = bothSnapshot.platforms.filter { $0.platform.station == tramStop }.flatMap(\.points).map { pt -> Double in
            let pe = (Double(pt.x) - bothGsiW.x) / Self.metre
            let pn = -(Double(pt.y) - bothGsiW.y) / Self.metre
            return pe * vx + pn * vy
        }.max() ?? -Double.infinity
        let tramStopGapM = -20.00 - tramPlatMaxY
        XCTAssertGreaterThan(tramStopGapM, 20.0, "stair south end Y=-20.00 m stays well north of drawn tram stop (gap=\(tramStopGapM) m)")

        // Verify stretched viaduct soffit (5.10 m * scale + ground) clears the tram's 6.50 m ceiling with 0 m² cut.
        let tramRailsMaxY = bothSnapshot.edges.compactMap { alignment -> Float? in
            guard let geom = bothWorld.trackGeometry(of: alignment.edge.id) else { return nil }
            let mid = geom.location(at: geom.length / 2).position
            let pe = (Double(mid.x) - bothGsiW.x) / Self.metre, pn = -(Double(mid.y) - bothGsiW.y) / Self.metre
            let lx = pe * ux + pn * uy, ly = pe * vx + pn * vy
            guard lx > 35 && lx < 60 && ly > -35 && ly < 25 else { return nil }
            let h = Float(Double(mid.z) / Self.metre)
            return h < 15 ? (bothBuilder.point(mid) + Map3DScene.Builder.lifted).y : nil
        }.max() ?? 12.0
        let scale = (bothPlace.rails?.drawn ?? 6.8) / (bothPlace.rails?.model ?? 6.8)
        let bridgeSoffitY = bothPlace.ground + 5.10 * scale
        XCTAssertGreaterThan(bridgeSoffitY, tramRailsMaxY + Map3DTrainRoom.trackAbove,
                             "viaduct bridge soffit (\(bridgeSoffitY) m) clears tram ceiling (\(tramRailsMaxY + Map3DTrainRoom.trackAbove) m)")

        print("STATION-LANDMARK jp-station-shin-suizenji: sceneryGround=\(sceneryPlace.ground) m (foot=[\(sceneryLow)..\(sceneryHigh)] m, sunk=\(scenerySunk) m), tramOnly(intr=\(tramOnlyPlace.intrusion) m² / \(tramOnlyPlace.share * 100)%, shift=\(tramOnlyShiftM) m), hohiDrawn=\(hohiDrawn) m (rails=\(String(describing: hohiPlace.rails)), shift=\(hohiShiftM) m, intr=\(hohiPlace.intrusion) m² (\(hohiPlace.share * 100)%), carIntr=\(hohiCarIntr) m², nearCut=\(hohiNearCut) m², farCut=\(hohiFarCut) m², angleOff=\(bestAngleOff)°), both(HH+Tram): shift=\(bothShiftM) m, intr=\(bothPlace.intrusion) m² (\(bothPlace.share * 100)%), nearCut=\(bothNearCut) m², farCut=\(bothFarCut) m², sunk=\(bothSunk) m, bridgeSoffit=\(bridgeSoffitY) m vs tramCeil=\(tramRailsMaxY + Map3DTrainRoom.trackAbove) m, tramStopGap=\(tramStopGapM) m, gaps(NW/SE/NE)=(\(nwMinGapM), \(seMinGapM), \(neMinGapM)) m, coordShift=(\(shiftEastM), \(shiftNorthM)) m")

        XCTAssertEqual(bothShiftM, 0, accuracy: 0.01, "maxShift: 0 keeps station locked with both Hohi + Tram bought")
        XCTAssertTrue(bothPlace.stands, "jp-station-shin-suizenji stands with Hohi + Tram bought (share=\(bothPlace.share))")
        XCTAssertTrue(bothBuilt.contains(landmark.id), "jp-station-shin-suizenji built with Hohi + Tram bought")
        XCTAssertLessThan(bothPlace.share, 0.06, "Hohi+Tram combined cut share under 6% (budget 15%)")
        XCTAssertLessThan(bothNearCut, 0.01, "Hohi+Tram near cut clear")
        XCTAssertLessThan(bothFarCut, 0.01, "Hohi+Tram far cut clear")
        XCTAssertLessThan(bothSunk, Map3DLandmarkGroundTests.sunk, "bought floor stays clear of drawnGround (sunk=\(bothSunk) m)")
    }
}
