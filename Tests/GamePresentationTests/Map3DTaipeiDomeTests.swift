import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1931: the Taipei Performing Arts Center, Taipei Dome and Tao
/// Zhu Yin Yuan, the studio's models: as they were passed, where the real
/// ones stand, neither in the ground nor over it wherever the game began,
/// clear of the streets and of the metro, with the real buildings they are
/// made from not drawn again in them and their neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DTaipeiDomeTests: XCTestCase {
    private static let arts = Map3DTaipeiPerformingArtsCenter.registration
    private static let dome = Map3DTaipeiDome.registration
    private static let tower = Map3DTaoZhuYinYuan.registration
    private static let all = [arts, dome, tower]
    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    func testTheModelsAreTheStudios() throws {
        let artsGlass = [Map3DPalette.slateRoofTile, Map3DPalette.playerRim, Map3DPalette.tunnelLining]
        let towerGlass = [Map3DPalette.slateRoofTile, Map3DPalette.playerRim, Map3DPalette.paneSky]
        for (landmark, near, far, glass) in [(Self.arts, 4_164, 1_432, artsGlass), (Self.dome, 4_466, 1_536, [Map3DPalette.paneSky]),
                                             (Self.tower, 4_944, 1_976, towerGlass)] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), landmark.size.z, accuracy: 0.011, landmark.id)
                // Its windows are glass, lit at night, all upright; nothing
                // else is.
                let panes = model.vertices.filter { $0.layer != LandmarkMesh.plain }
                XCTAssertEqual(Set(panes.map(\.color)), Set(glass), landmark.id)
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.05 }, landmark.id)
            }
        }
    }

    /// Each within a centimetre of where the studio measured it from its
    /// own origin (the real building's outline's centroid), near and far:
    /// the registration's place is the middle of the model, moved off that
    /// origin with it.
    func testTheyStandWhereTheRealOnesDo() throws {
        for full in [true, false] {
            try assertBox(Self.arts, from: (25.0851095, 121.5242091), full: full, west: -47.31, east: full ? 52.38 : 52.19, south: -63.54, north: 62.20)
            try assertBox(Self.dome, from: (25.0423747, 121.5595522), full: full, west: -109.81, east: 115.90, south: full ? -82.50 : -82.47, north: 85.50)
            try assertBox(Self.tower, from: (25.0385389, 121.5703608), full: full, west: -34.60, east: 34.60, south: -34.73, north: 34.73)
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under them in
    /// each game: at every one of 16 beginnings no foot is in the air.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let metresPerDegree = 111_319.49
        for landmark in Self.all {
            let id = landmark.id, near = landmark.model(full: true)
            // Its feet, near and far, each place once.
            let feet = Set([near, landmark.model(full: false)].flatMap(\.vertices).filter { $0.z < 0.06 }.map { SIMD2($0.x, $0.y) })
            XCTAssertGreaterThan(feet.count, 50, id)
            var gap = Float.infinity, buried = -Float.infinity, base = Float(0)
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(
                    map: "taiwan", latitude: landmark.latitude + north / metresPerDegree,
                    longitude: landmark.longitude + east / (metresPerDegree * cos(landmark.latitude * .pi / 180)), half: 300)
                let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                let centre = builder.point(x: place.x, y: place.y, height: 0)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                XCTAssertEqual(footing.plinth != nil, id == Self.dome.id, id)
                let bottom = footing.plinth?.bottom ?? 0
                base = max(base, -bottom)
                for foot in feet {
                    let ground = builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground
                    gap = min(gap, ground - bottom)
                    buried = max(buried, ground - landmark.sink)
                }
            }
            print("DECISION-1931 \(id): its feet at least \(gap) m in the ground, the ground at most \(buried) m over its floor, its base \(base) m")
            XCTAssertGreaterThan(gap, 0.2, "\(id): in the air")
            // The arts center's floor is on the ground at its middle; the
            // ground is highest at the globe's legs, east.
            XCTAssertLessThan(buried, id == Self.arts.id ? 1 : 0.05, "\(id): its floor in the ground")
            XCTAssertLessThan(base, 2, "\(id): a step, no tower")
        }
    }

    /// No street under anything of theirs but the service drive that ends
    /// at the arts center's loading bay, under the Blue Box, 9.9 m up; the
    /// real building each is made from not drawn again, and no other taken
    /// or drawn in them: the shopping centre round the dome's west side
    /// (OpenStreetMap way 442195152) stays.
    func testOnTheMap() throws {
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        for landmark in Self.all {
            let id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            builder.target = .near
            let vertices = landmark.model(full: true).vertices
            let points = Set(vertices.map { SIMD2($0.x, $0.y) })
            // What of it is as low as a lorry.
            let low = Set(vertices.filter { $0.z < landmark.sink + 4.5 }.map { SIMD2($0.x, $0.y) })

            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 260 else { continue }
                    streets += 1
                    let clear = id == Self.arts.id && road.kind == .service ? low : points
                    let least = clear.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                    XCTAssertGreaterThan(least, half, "\(id): on a \(road.kind) road")
                }
            }
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")

            let placed = Self.triangles(builder)
            var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 200 else { continue }
                // Drawn by the scene itself, one at a time.
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    gone.append(middle)
                    continue
                }
                stays.append(ring)
                let xs = ring.map(\.x), ys = ring.map { -$0.z }
                guard let west = xs.min(), let east = xs.max(), let south = ys.min(), let north = ys.max() else { continue }
                let within = points.filter { $0.x > west && $0.x < east && $0.y > south && $0.y < north }
                XCTAssertFalse(within.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1931 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 200 m")
            XCTAssertEqual(gone.count, 1, "\(id): its own outline and no other")
            XCTAssertLessThan(try XCTUnwrap(gone.first.map { hypot($0.x, $0.z) }), 20, id)
            XCTAssertGreaterThan(stays.count, 3, "\(id): its neighbours")
            for spot in landmark.keeps {
                XCTAssertTrue(stays.contains { Self.inside(spot.east, spot.north, $0) }, "\(id): the building at \(spot)")
            }
        }
        XCTAssertEqual(Self.all.map(\.keeps.count), [0, 1, 0])
    }

    /// The arts center stands beside Jiantan station on the metro's
    /// viaduct before it is bought and after, clear of the game's own
    /// track and platforms.
    func testTheArtsCenterStandsBesideTheBoughtMetroStation() throws {
        let real = try BundledRealData.station("劍潭", in: "mrt")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(real.anchor))
        try world.mapGround()
        world.setUnlimitedFunds(true)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        XCTAssertTrue(try Map3DStationLandmarksTests.built(round: Self.arts, world: session.world, heights: session.heights).built.contains(Self.arts.id))
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "mrt")), session.message?.text ?? "")
        XCTAssertTrue(session.world.stations.contains { $0.name == "劍潭" })
        let (builder, built) = try Map3DStationLandmarksTests.built(round: Self.arts, world: session.world, heights: session.heights)
        XCTAssertTrue(built.contains(Self.arts.id), "beside the station bought")
        XCTAssertFalse(builder.state.track.trackLines.isEmpty)
        XCTAssertFalse(builder.state.platforms.laidPlatforms.isEmpty)
    }

    private func assertBox(_ landmark: Map3DLandmarkRegistration, from origin: (latitude: Double, longitude: Double), full: Bool,
                           west: Float, east: Float, south: Float, north: Float) throws {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: origin.latitude, longitudeDegrees: origin.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let start = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let shift = (east: Float((middle.x - start.x) / metre), north: Float(-(middle.y - start.y) / metre))
        let points = landmark.model(full: full).vertices, what = "\(landmark.id) \(full)"
        XCTAssertEqual(try XCTUnwrap(points.map(\.x).min()) + shift.east, west, accuracy: 0.01, what)
        XCTAssertEqual(try XCTUnwrap(points.map(\.x).max()) + shift.east, east, accuracy: 0.01, what)
        XCTAssertEqual(try XCTUnwrap(points.map(\.y).min()) + shift.north, south, accuracy: 0.01, what)
        XCTAssertEqual(try XCTUnwrap(points.map(\.y).max()) + shift.north, north, accuracy: 0.01, what)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (-a.z > y) != (-b.z > y) {
            if x < (b.x - a.x) * (y + a.z) / (a.z - b.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
