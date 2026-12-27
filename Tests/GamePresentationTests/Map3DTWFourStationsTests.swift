import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 945 (continued): integration tests for the four Taiwan Studio
/// stations — Hsinchu (`station-hsinchu`), Old Taichung (`station-taichung-old`),
/// Dongshan (`station-dongshan`), and Chishang (`station-chishang`).
final class Map3DTWFourStationsTests: XCTestCase {
    private func catalogStation(_ id: String) throws -> Map3DStationKit.Station {
        try XCTUnwrap(Map3DStationKit.stations.first { $0.id == id })
    }

    /// All four stations and their `-far` LODs decode with exact triangle counts
    /// (zero loss), grounded at Z = 0, exact bounding boxes, valid Map3DPalette
    /// colours only, and match their exact TRA catalog station IDs, names, and
    /// coordinates.
    func testAllFourStationsDecodeAndMatchCatalog() throws {
        struct Spec {
            let station: Map3DStudioStation
            let name: String
            let profile: Map3DStationKit.Profile
            let lat: Double
            let lon: Double
            let nearTris: Int
            let farTris: Int
            let length: Float
            let depth: Float
            let height: Float
            let maxY: Float
        }

        let specs: [Spec] = [
            Spec(station: .hsinchu, name: "新竹", profile: .hsinchu,
                 lat: 24.801366, lon: 120.971706,
                 nearTris: 3536, farTris: 1496, length: 46.0, depth: 16.5, height: 20.5, maxY: 6.0),
            Spec(station: .taichungOld, name: "臺中", profile: .taichung,
                 lat: 24.137047, lon: 120.686877,
                 nearTris: 3532, farTris: 1472, length: 58.0, depth: 14.7, height: 19.2, maxY: 6.0),
            Spec(station: .dongshan, name: "冬山", profile: .regional,
                 lat: 24.636781, lon: 121.792017,
                 nearTris: 3604, farTris: 1408, length: 80.0, depth: 22.0, height: 15.2, maxY: 11.0),
            Spec(station: .chishang, name: "池上", profile: .regional,
                 lat: 23.126317, lon: 121.219434,
                 nearTris: 2012, farTris: 868, length: 52.0, depth: 17.5, height: 11.2, maxY: 6.0),
        ]

        let paletteHexes = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .map { Map3DColor.rgb(UInt32($0, radix: 16)!) }
        )

        for spec in specs {
            let entry = try catalogStation(spec.station.rawValue)
            XCTAssertEqual(entry.name, spec.name, spec.station.name)
            XCTAssertEqual(entry.system, "tra_sched", spec.station.name)
            XCTAssertEqual(entry.profile, spec.profile, spec.station.name)
            XCTAssertEqual(entry.latitude, spec.lat, accuracy: 0.0005, spec.station.name)
            XCTAssertEqual(entry.longitude, spec.lon, accuracy: 0.0005, spec.station.name)

            let near = try XCTUnwrap(spec.station.model(far: false), spec.station.name)
            let far = try XCTUnwrap(spec.station.model(far: true), spec.station.name)
            XCTAssertEqual(near.triangleCount, spec.nearTris, "\(spec.station.name) near tris")
            XCTAssertEqual(far.triangleCount, spec.farTris, "\(spec.station.name) far tris")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(spec.station.name) far < half near")

            // Every colour in the station's palette is an existing Map3DPalette slot.
            for colour in spec.station.meshPalette {
                XCTAssertTrue(paletteHexes.contains(colour), "\(spec.station.name): colour not in Map3DPalette")
            }

            for model in [near, far] {
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02, model.name)
                XCTAssertEqual(model.maximum.x - model.minimum.x, spec.length, accuracy: 0.05, model.name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, spec.depth, accuracy: 0.05, model.name)
                XCTAssertEqual(model.maximum.y, spec.maxY, accuracy: 0.02, model.name)
                XCTAssertEqual(model.maximum.z, spec.height, accuracy: 0.05, model.name)
                XCTAssertTrue(model.vertices.allSatisfy { spec.station.meshPalette.contains($0.color) }, model.name)
            }
        }
    }

    /// Signature architectural details of Hsinchu, Old Taichung, and Chishang
    /// appear in both near and far LODs.
    func testHeritageAndChishangArchitecturalFeatures() throws {
        for far in [false, true] {
            let hsinchu = try XCTUnwrap(Map3DStudioStation.hsinchu.model(far: far))
            // Washed stucco walls, green Mansard roof, metallic clock tower dome.
            for colour in [Map3DPalette.trackPaving, Map3DPalette.trackLawn, Map3DPalette.tankSteel,
                           Map3DPalette.steel, Map3DPalette.shadedGlass] {
                XCTAssertTrue(hsinchu.vertices.contains { $0.color == colour }, "hsinchu far=\(far)")
            }
            // Clock tower needle peaks above 20 m on the main hall side (X ≈ −9 m).
            let hsinchuTop = hsinchu.vertices.filter { $0.z > 19.5 }
            XCTAssertFalse(hsinchuTop.isEmpty)
            XCTAssertLessThan(hsinchuTop.map(\.x).max() ?? 99, 0)

            let taichung = try XCTUnwrap(Map3DStudioStation.taichungOld.model(far: far))
            // Tatsuno red brick, terrazzo bands, slate hip roof, verdigris spire.
            for colour in [Map3DPalette.hallWalls[3], Map3DPalette.terrazzo, Map3DPalette.roofSlate,
                           Map3DPalette.gymGreen, Map3DPalette.sidewalk, Map3DPalette.shadedGlass] {
                XCTAssertTrue(taichung.vertices.contains { $0.color == colour }, "taichung far=\(far)")
            }
            // Central spire rises above 18 m on the 1917 main hall side (X > 0).
            let taichungTop = taichung.vertices.filter { $0.z > 18.0 }
            XCTAssertFalse(taichungTop.isEmpty)
            XCTAssertGreaterThan(taichungTop.map(\.x).min() ?? -99, 0)

            let chishang = try XCTUnwrap(Map3DStudioStation.chishang.model(far: far))
            // Silver metal granary roof, grey monitor, glulam wood, dark timber, sky-reflected panes.
            for colour in [Map3DPalette.tinRoofs[2], Map3DPalette.tankStand, Map3DPalette.timber,
                           Map3DPalette.trunk, Map3DPalette.timberSiding, Map3DPalette.shadedGlass,
                           Map3DPalette.tinAwnings[3]] {
                XCTAssertTrue(chishang.vertices.contains { $0.color == colour }, "chishang far=\(far)")
            }
        }
    }

    /// Dongshan's elevated melon-canopy station keeps the full through-track
    /// clearance envelope (`X ±40, Y ±6.5, Z 7.55..12.60 m`) unobstructed in
    /// both near and far LODs, and stretches its V-piers cleanly for elevated
    /// `railTop = 10 m` while leaving the detached ground hall at `Z ≤ 4.2 m`.
    func testDongshanThroughTrackClearanceAndVerticalStretch() throws {
        XCTAssertTrue(Map3DStudioStation.dongshan.isThroughTrack)
        XCTAssertFalse(Map3DStudioStation.hsinchu.isThroughTrack)
        XCTAssertFalse(Map3DStudioStation.taichungOld.isThroughTrack)
        XCTAssertFalse(Map3DStudioStation.chishang.isThroughTrack)

        for far in [false, true] {
            let model = try XCTUnwrap(Map3DStudioStation.dongshan.model(far: far))
            // No triangle centroid or vertex intrudes inside the through-track clearance box.
            for start in stride(from: 0, to: model.vertices.count, by: 3) {
                let a = model.vertices[start], b = model.vertices[start + 1], c = model.vertices[start + 2]
                let cx = (a.x + b.x + c.x) / 3
                let cy = (a.y + b.y + c.y) / 3
                let cz = (a.z + b.z + c.z) / 3
                let inside = abs(cx) < 40.0 && abs(cy) < 6.45 && cz > 7.56 && cz < 12.59
                XCTAssertFalse(inside, "Dongshan far=\(far) triangle centroid (\(cx), \(cy), \(cz)) inside clearance")
            }

            // Stretch to Taiwan viaduct standard `railTop = 10.0 m`.
            var stretched = Map3DMesh()
            Map3DDongshanStation.append(model, to: &stretched, at: .zero,
                                        forward: Map3DPoint(1, 0, 0), left: Map3DPoint(0, 0, -1), railTop: 10.0)
            XCTAssertEqual(stretched.triangleCount, model.triangleCount, "zero triangle loss on stretch")
            let bounds = try XCTUnwrap(stretched.bounds)
            XCTAssertEqual(bounds.min.y, 0, accuracy: 0.02, "grounded at y = 0")
            // Expected lift delta = (10.0 - 0.4) - 7.5 = +2.1 m -> canopy ridge at 15.2 + 2.1 = 17.3 m.
            XCTAssertEqual(bounds.max.y, 17.3, accuracy: 0.05, "canopy lifted to match railTop = 10 m")
            // Detached ground hall (hallBrick) remains anchored on the ground at y ∈ [0, 4.2 m].
            let hallYs = stretched.vertices.filter { $0.color == Map3DPalette.redBrick }.map(\.y)
            XCTAssertFalse(hallYs.isEmpty)
            XCTAssertEqual(hallYs.min() ?? 99, 0, accuracy: 0.05)
            XCTAssertLessThanOrEqual(hallYs.max() ?? 99, 4.25)
        }
    }

    /// On an elevated viaduct at Dongshan, `addStations` places Dongshan as a
    /// through-track studio station straddling the tracks, excludes generic
    /// viaduct piers inside its 80 × 22 m footprint, and suppresses generic kit
    /// platform canopies under its melon-trellis roof.
    func testDongshanElevatedThroughTrackPlacementInSceneBuilder() throws {
        let dongshanEntry = try catalogStation(Map3DStudioStation.dongshan.rawValue)
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: dongshanEntry.latitude, longitudeDegrees: dongshanEntry.longitude))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let pos = frame.worldPosition(latitude: dongshanEntry.latitude, longitude: dongshanEntry.longitude)
        let reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: pos.x - reach, minY: pos.y - reach, maxX: pos.x + reach, maxY: pos.y + reach)

        let stationID = StationID(rawValue: 1)
        var builder = Map3DScene.Builder(originX: pos.x.rounded(), originY: pos.y.rounded(), region: region, world: world)
        let yRail: Float = 10.0
        builder.state.platforms.laidPlatforms = [
            Map3DScene.Builder.LaidPlatform(station: stationID,
                                            line: [Map3DPoint(-60, yRail, -2.5), Map3DPoint(60, yRail, -2.5)],
                                            offset: -2.0, width: 3.0, structure: .elevated, island: false, edge: nil, tramStop: false),
            Map3DScene.Builder.LaidPlatform(station: stationID,
                                            line: [Map3DPoint(-60, yRail, 2.5), Map3DPoint(60, yRail, 2.5)],
                                            offset: 2.0, width: 3.0, structure: .elevated, island: false, edge: nil, tramStop: false),
        ]

        let placed = try XCTUnwrap(builder.planThroughTrackStudioStation(.dongshan, indices: [0, 1]))
        XCTAssertEqual(placed.station, .dongshan)
        XCTAssertEqual(placed.railTop, 10.0, accuracy: 0.05)
        XCTAssertEqual(placed.origin.x, 0, accuracy: 0.1)
        XCTAssertEqual(placed.origin.z, 0, accuracy: 0.1)
        XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(0, 5, 0)))
        XCTAssertTrue(placed.pierExclusion.contains(Map3DPoint(39, 5, 10)))
        XCTAssertFalse(placed.pierExclusion.contains(Map3DPoint(42, 5, 0)))

        let cells = builder.addThroughTrackStudioStation(placed)
        XCTAssertFalse(cells.isEmpty)
        XCTAssertEqual(builder.state.stations.houseTriangleCount, 3604)
        XCTAssertEqual(builder.state.stations.houseFootprints.count, 1)
    }

    /// Zero overlap / double-drawing between `Map3DStationExteriorBatch1` and
    /// `Map3DStudioStation` for Hsinchu and Taichung:
    /// - `hsinchuTRA` replaces the old procedural boxes with the exact studio
    ///   `station-hsinchu` mesh (3,536 near / 1,496 far) plus OSM outline only.
    /// - `taichungTRA` replaces the old procedural brick station with
    ///   `station-taichung-old` (3,532 / 1,472) plus OSM outline only; the
    ///   2016 elevated station is a landmark since decision 2293.
    /// - Neither retains the retired procedural colours (`0x899780`, `0xE5D8C3`,
    ///   `0xC79C89`, `0x90979E`), and `Map3DExteriorStudy.study(for:)` maps
    ///   both profiles so `addStations` never double-draws `addHouse` beside them.
    func testZeroDoubleDrawingWithBatch1ForHsinchuAndTaichung() throws {
        XCTAssertEqual(Map3DExteriorStudy.study(for: .hsinchu), .batch1(.hsinchuTRA))
        XCTAssertEqual(Map3DExteriorStudy.study(for: .taichung), .batch1(.taichungTRA))

        let retired: [UInt32] = [0x899780, 0xE5D8C3, 0xF1EADD, 0xAFC7CD, 0xC79C89, 0x90979E].map(Map3DColor.rgb)

        // Hsinchu Batch-1 study = studio mesh + 16-segment ground outline (32 tris).
        let hsinchuNear = Map3DStationExteriorBatch1.model(for: .hsinchuTRA, detail: .near)
        let hsinchuFar = Map3DStationExteriorBatch1.model(for: .hsinchuTRA, detail: .far)
        let hsinchuOutlineTris = Map3DStationExteriorBatch1.hsinchuFootprint.count * 2
        XCTAssertEqual(hsinchuNear.triangleCount, 3536 + hsinchuOutlineTris)
        XCTAssertEqual(hsinchuFar.triangleCount, 1496 + hsinchuOutlineTris)
        for colour in retired {
            XCTAssertFalse(hsinchuNear.vertices.contains { $0.color == colour }, "retired colour in hsinchuTRA")
        }
        // Night glass (`paneDark` -> `curtainGlass`) is active in sceneMesh for both LODs.
        for detail in [Map3DStationExteriorBatch1.LevelOfDetail.near, .far] {
            let scene = Map3DStationExteriorBatch1.sceneMesh(for: .hsinchuTRA, detail: detail)
            XCTAssertGreaterThan(scene.vertices.filter { $0.layer == Map3DVertex.curtainGlass }.count, 12,
                                 "hsinchuTRA \(detail) curtainGlass")
        }

        // Taichung Batch-1 study = studio Old Taichung mesh + 11-segment ground outline (no retired brick/roof).
        let taichungNear = Map3DStationExteriorBatch1.model(for: .taichungTRA, detail: .near)
        let taichungFar = Map3DStationExteriorBatch1.model(for: .taichungTRA, detail: .far)
        let taichungOutlineTris = Map3DStationExteriorBatch1.oldFootprint.count * 2
        XCTAssertEqual(taichungNear.triangleCount, 3532 + taichungOutlineTris)
        XCTAssertEqual(taichungFar.triangleCount, 1472 + taichungOutlineTris)
        for colour in retired {
            XCTAssertFalse(taichungNear.vertices.contains { $0.color == colour }, "retired colour in taichungTRA")
        }
    }
}
