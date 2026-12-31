import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2280: Kaohsiung's two ferry terminals, Gushan's and Cijin's, and
/// Huis Ten Bosch's tower and the block round its foot, from the studio's
/// models: each over the very ground it was surveyed on, its floor on the
/// drawn ground and its footings in it; clear of the streets and the houses
/// beside it, of the real buildings only its own not drawn again, no tree or
/// lamp of the map's in it; its light after dark on its lines and windows.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DFerryTerminalsAndHuisTenBoschTests: XCTestCase {
    struct Site {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, and the middle of the footprint from it
        /// (metres east and north), where it is registered.
        let origin: (latitude: Double, longitude: Double)
        let middle: SIMD2<Float>
        let triangles: (near: Int, far: Int)
        /// Its lowest floor over the studio's 0 (its registration's `sink`
        /// over its foot).
        let floor: Float
    }

    static let gushan = Site(landmark: Map3DGushanFerry.registration, origin: (22.6198008, 120.2700518), middle: [3.56, 0.17],
                                     triangles: (3_456, 1_468), floor: 0.31)
    private static let cijin = Site(landmark: Map3DCijinFerry.registration, origin: (22.6139938, 120.2697235), middle: [-0.32, -4.10],
                                    triangles: (4_868, 2_064), floor: 0.62)
    private static let huisTenBosch = Site(landmark: Map3DHuisTenBosch.registration, origin: (33.0847, 129.7860), middle: [-8.40, 0.90],
                                           triangles: (7_998, 3_568), floor: 2.15)
    private static let sites = [gushan, cijin, huisTenBosch]

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertNotNil(Map3DLandmarkRegistry.registration(id), id)
            let (builder, frame) = try Self.scene(site)
            let at = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.05, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.05, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    XCTAssertEqual(try XCTUnwrap(values.min()), -size / 2, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual(try XCTUnwrap(values.max()), size / 2, accuracy: 0.02, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
        // The tower 105 m over its terrace, its vane's top the highest.
        XCTAssertEqual(Self.huisTenBosch.landmark.size.z - Self.huisTenBosch.landmark.sink - Self.huisTenBosch.floor, 105, accuracy: 0.01)
    }

    /// After dark: the white walls and railings of Gushan's, the white beams
    /// and bands of Cijin's brick, the tower's stone lines and balustrades at
    /// Huis Ten Bosch, and every window, near and far. The brick and the
    /// roofs stay plain.
    func testTheirLights() {
        let lit: [(Site, floodlit: Set<UInt32>, windows: UInt32, dark: Set<UInt32>)] = [
            (Self.gushan, [Map3DPalette.ground, Map3DPalette.paved], Map3DPalette.playerRim, [Map3DPalette.cityRoof, Map3DPalette.bridge, Map3DPalette.tankSteel]),
            (Self.cijin, [Map3DPalette.paved], Map3DPalette.paneSky, [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.steel, Map3DPalette.playerRim]),
            (Self.huisTenBosch, [Map3DPalette.concrete, Map3DPalette.portal], Map3DPalette.paneSky, [Map3DPalette.heritageBrick, Map3DPalette.arcade, Map3DPalette.paved]),
        ]
        for (site, floodlit, windows, dark) in lit {
            for full in [true, false] {
                let vertices = site.landmark.model(full: full).vertices, name = "\(site.landmark.id) \(full)"
                func colours(_ layer: Float) -> Set<UInt32> { Set(vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), floodlit, name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), [windows], name)
                XCTAssertTrue(colours(LandmarkMesh.plain).isSuperset(of: dark), name)
            }
        }
        // The lantern's windows, 80 m up, with those of the houses.
        for full in [true, false] {
            let heights = Self.huisTenBosch.landmark.model(full: full).vertices.filter { $0.layer == LandmarkMesh.curtain }.map(\.z)
            XCTAssertGreaterThan(heights.max() ?? 0, 80)
            XCTAssertLessThan(heights.min() ?? .infinity, 8)
        }
    }

    /// The drawn ground, the water at the quays with it, lies under every
    /// floor and over every footing, near and far, whichever of the ground's
    /// 64 m squares the game began on.
    func testTheyStandOnTheGround() throws {
        for site in Self.sites {
            var low = Float.infinity, high = -Float.infinity
            let feet = Set([true, false].flatMap { site.landmark.model(full: $0).vertices }.filter { $0.z < 0.01 }.map { SIMD2($0.x, $0.y) })
            XCTAssertGreaterThan(feet.count, 4)
            // An overseas map's game always begins at its own middle.
            for step in 0..<(site.landmark.map == "taiwan" ? 16 : 1) {
                var (builder, _) = try Self.scene(site, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
                let middle = builder.steadyGround(x: 0, z: 0)
                let ground = feet.map { builder.steadyGround(x: $0.x, z: -$0.y) - middle }
                low = min(low, ground.min() ?? 0)
                high = max(high, ground.max() ?? 0)
                let model = site.landmark.model(full: true)
                let footing = builder.landmarkFooting(of: model, body: LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: .zero, rotation: 0),
                                                      centre: .zero, baseHeight: 0, sink: site.landmark.sink, deck: nil, registration: site.landmark)
                XCTAssertNil(footing.plinth, site.landmark.id)
            }
            print("DECISION-2280 \(site.landmark.id): the ground under it \(low) to \(high) m from that at its middle, its floor \(site.floor) m over that, its foot \(site.landmark.sink) m under")
            XCTAssertGreaterThan(low, 0.3 - site.landmark.sink, "\(site.landmark.id): its footings show")
            // The street beside Gushan's lies over the two eastern corners
            // of its quay, as it slopes down to it, and over no more.
            XCTAssertLessThan(high, site.floor + (site.landmark.id == Self.gushan.landmark.id ? 0.3 : -0.05), "\(site.landmark.id): the ground over its floor")
        }
    }

    /// No street for cars runs through any of them (Gushan's own lanes for
    /// scooters do, service roads over its paving); of the real buildings
    /// only its own are not drawn again, and none of the others is in it.
    func testOnTheMap() throws {
        for (site, own) in [(Self.gushan, 2), (Self.cijin, 1), (Self.huisTenBosch, 1)] {
            let id = site.landmark.id
            var (builder, frame) = try Self.scene(site)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            let points = Set([true, false].flatMap { site.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
            let map = Map3DBaseMap(tiles: try Self.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var street = Float.infinity, streets = 0
            for road in map.groundRoads where road.kind != .service || id != Self.gushan.landmark.id {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                    streets += 1
                    street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
                }
            }
            builder.target = .near
            let placed = Self.triangles(builder)
            var gone: [String] = [], stays = 0, nearest: [Float] = []
            for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 200 else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Self.triangles(before) > Self.triangles(bare) else { continue }
                guard Self.triangles(alone) > placed else {
                    gone.append("(\(middle.x), \(-middle.z))")
                    continue
                }
                stays += 1
                nearest.append(zip(ring, ring.dropFirst() + ring.prefix(1)).map { a, b in
                    points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity
                }.min() ?? .infinity)
            }
            print("DECISION-2280 \(id): the nearest of \(streets) streets \(street) m away; not drawn \(gone); \(stays) drawn within 200 m, the nearest \(nearest.sorted().prefix(4)) m away")
            XCTAssertEqual(gone.count, own, "\(id): \(gone)")
            XCTAssertGreaterThan(streets, 0, id)
            XCTAssertGreaterThan(street, 0, "\(id): on a street")
            XCTAssertGreaterThan(stays, 3, id)
            XCTAssertGreaterThan(nearest.min() ?? 0, 0.3, "\(id): a building in it")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let (builder, _) = try Self.scene(site)
            let half = 110 * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Self.baseMap(site), cityTiles: [], heights: try Self.heights(site), landCover: nil, lineBands: nil,
                                   railways: nil, temples: nil, water: try Self.water(site))
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let plan = LandmarkPlan(site.landmark.model(full: false).placed(origin: .zero, ground: 0, rotation: 0))
            let standing = props.filter(plan.covers)
            print("DECISION-2280 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and a
    /// line along the street behind Cijin's, inside the box round it but
    /// clear of its own outline, leaves it standing.
    func testTheTrackKeepsClear() throws {
        func stands(_ site: Site, _ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) throws -> Bool {
            var (crossed, frame) = try Self.scene(site)
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id)
        }
        for site in Self.sites {
            XCTAssertFalse(try stands(site, [-120, 0], [120, 0]), "\(site.landmark.id): through it")
            XCTAssertTrue(try stands(site, [-120, 0], [120, 0], .tunnel), "\(site.landmark.id): a tunnel under it")
        }
        let body = try XCTUnwrap(Self.cijin.landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        for full in [true, false] {
            XCTAssertTrue(Self.cijin.landmark.model(full: full).vertices.allSatisfy { Map3DScene.Builder.comes(Map3DPoint($0.x, 0, -$0.y), within: 0.02, of: body) })
        }
        let along = simdUnit(SIMD2(2, -3)), behind = SIMD2<Float>(-34.60, 25.67) - SIMD2(3, 2) / Float(13).squareRoot() * 8
        XCTAssertTrue(try stands(Self.cijin, behind - along * 60, behind + along * 130), "along the street behind it")
    }

    // MARK: -

    /// The scene round a landmark's middle, in a game begun `east` and
    /// `north` metres from it, its ground levelled as the map draws it.
    static func scene(_ site: Site, east: Double = 0, north: Double = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let landmark = site.landmark, grid = try water(site)
        var world: GameWorld
        if landmark.map == "taiwan" {
            let degree = 111_319.49
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                                 longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
            let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
            world = GameWorld.newGame(anchor: anchor, land: [], water: grid.cells(frame: start, bounds: GameWorld.newGameBounds))
        } else {
            world = GameWorld.newOverseasGame(try ground(site))
        }
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: try heights(site))
        builder.state.water.grid = grid
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return (builder, frame)
    }

    private static func ground(_ site: Site) throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[site.landmark.map]).get()
    }

    private static func heights(_ site: Site) throws -> HeightGrid? {
        site.landmark.map == "taiwan" ? try Map3DPlacementAuditLandmarksTests.taiwanHeights.get() : try ground(site).heights
    }

    private static let resources = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources")
    private static let taiwanWater = Result { try WaterGrid(data: Data(contentsOf: resources.appendingPathComponent("RealWorld/taiwan_water.json"))) }

    private static func water(_ site: Site) throws -> WaterGrid {
        site.landmark.map == "taiwan" ? try taiwanWater.get() : try XCTUnwrap(ground(site).water)
    }

    static func baseMap(_ site: Site) throws -> BaseMapTiles {
        guard site.landmark.map != "taiwan" else {
            return try BaseMapTiles(data: Data(contentsOf: resources.appendingPathComponent("BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        }
        let maps = try ground(site).baseMaps
        return try BaseMapTiles(data: XCTUnwrap(maps.first), cities: Array(maps.dropFirst()))
    }

    static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}

private func simdUnit(_ v: SIMD2<Float>) -> SIMD2<Float> { v / (v * v).sum().squareRoot() }
