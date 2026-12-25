import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2198: the Dragon and Tiger Pagodas, the studio's second model:
/// as it was passed, over the very water it was surveyed on (its two towers
/// on their OpenStreetMap outlines), its decks over the pond and every pier
/// down in its bed wherever the game began, no street through it, and of
/// the real buildings only its own four outlines not drawn again.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DDragonTigerPagodasTests: XCTestCase {
    private typealias Box = (west: Float, east: Float, south: Float, north: Float)
    private static let landmark = Map3DDragonTigerPagodas.registration
    /// Its box, metres east and north of the studio's origin, which is where
    /// it is registered.
    private static let box: Box = (-39.08, 39.08, -25.12, 25.12)
    /// The studio's water over the foot of the piers.
    private static let water: Float = 1.5

    /// Every triangle kept, near and far in one box, a centimetre or two
    /// from where the studio measured it, and the spires over the middles of
    /// the two towers' OpenStreetMap outlines (ways 81161400 and 81161399).
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        for full in [true, false] {
            let model = landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, full ? 8_990 : 3_780, "\(full)")
            func reach(_ spots: [Map3DVertex]) throws -> Box {
                (try XCTUnwrap(spots.map(\.x).min()), try XCTUnwrap(spots.map(\.x).max()),
                 try XCTUnwrap(spots.map(\.y).min()), try XCTUnwrap(spots.map(\.y).max()))
            }
            let whole = try reach(model.vertices)
            print("DECISION-2198 box \(full) \(whole)")
            XCTAssertEqual(whole.west, Self.box.west, accuracy: 0.03, "\(full)")
            XCTAssertEqual(whole.east, Self.box.east, accuracy: 0.03, "\(full)")
            XCTAssertEqual(whole.south, Self.box.south, accuracy: 0.03, "\(full)")
            XCTAssertEqual(whole.north, Self.box.north, accuracy: 0.03, "\(full)")
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()) - Self.water, 31.5, accuracy: 0.02, "\(full)")
            for (name, east, north) in [("the dragon's tower", Float(30.56), Float(3.57)), ("the tiger's", 23.43, -16.68)] {
                let spire = try reach(model.vertices.filter { $0.z > Self.water + 28.5 && ($0.y > -6) == (north > -6) })
                XCTAssertEqual((spire.west + spire.east) / 2, east, accuracy: 0.1, "\(name) \(full)")
                XCTAssertEqual((spire.south + spire.north) / 2, north, accuracy: 0.1, "\(name) \(full)")
            }
            // No glass, nothing lit after dark.
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "\(full)")
        }
    }

    /// The map's 64 m cells of water lie a little differently under it in
    /// each game: at every one of 64 beginnings, 8 m apart, the ground the map
    /// draws under it is as high as the rest of the pond's, the foot of every
    /// pier is in it, and the pond drawn over it is a metre and more under
    /// all of its decks. (Before its ``Map3DLevelledSite`` the bank came up to
    /// 1.9 m over them in 14 of the 64, and in one the piers hung 0.5 m over
    /// the ground.)
    func testItStandsInItsPondWhereverTheGameBegan() throws {
        let landmark = Self.landmark, models = [landmark.model(full: true), landmark.model(full: false)], near = models[0]
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        XCTAssertGreaterThan(feet.count, 200)
        let lift = Map3DScene.Builder.lift(of: .water)
        // Its decks: the bridge, the landings, the platform and the walk.
        let decks = models.flatMap { Self.spots(of: $0) { (1.35...1.65).contains($0.z - Self.water) } }
        XCTAssertGreaterThan(decks.count, 1_000)
        var least = Float.infinity, over = -Float.infinity
        for step in 0..<64 {
            var (builder, centre) = try Self.scene(landmark, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
            let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
            XCTAssertNil(footing.plinth)
            let foot = feet.map { builder.drawnGround(x: centre.x + $0.x, z: centre.z - $0.y) - footing.ground }.min() ?? 0
            let covers = decks.map { builder.drawnGround(x: centre.x + $0.x, z: centre.z - $0.y) + lift - footing.ground - $0.z }
            let high = covers.max() ?? 0
            for east in [Float(-39), 0, 39, 80, 120] { XCTAssertEqual(builder.drawnGround(x: centre.x + east, z: centre.z), 8, accuracy: 0.001, "\(step): the pond \(east) m east") }
            least = min(least, foot)
            over = max(over, high)
        }
        print("DECISION-2198 its feet at least \(least) m in the ground, the pond \(-over) m or more under its decks")
        XCTAssertGreaterThan(least, 1, "in the air")
        XCTAssertLessThan(over, -1, "the water over its deck")
    }

    /// Of the real buildings, its own four outlines not drawn again and no other
    /// left out, none of the others under anything of it, no street through
    /// it, and the pond under it.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let landmark = Self.landmark
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        builder.fixLevelledSites(frame: frame, under: builder.world.railwaySnapshot())
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        let near = landmark.model(full: true)
        // Each place once: many corners stand over one another.
        let points = Set([near, landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0, clear = Float.infinity
        for road in map.groundRoads {
            let half = road.kind.width(ramp: road.isRamp) / 2
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = SIMD2(Float(a.x), -Float(a.z)), to = SIMD2(Float(b.x), -Float(b.z))
                guard Map3DScene.Builder.distance(.zero, Map3DPoint(from.x, 0, -from.y), Map3DPoint(to.x, 0, -to.y)) < 250 else { continue }
                streets += 1
                let gap = Self.distance(from, to, to: near) - half
                clear = min(clear, gap)
            }
        }
        XCTAssertGreaterThan(clear, 0, "on a street")
        XCTAssertGreaterThan(streets, 5, "the streets round it")
        let covers = Set(map.areas.filter { area in area.rings.first.map { ring in points.contains { Self.inside($0.x, $0.y, ring.map { Map3DPoint(Float($0.x), 0, Float($0.z)) }) } } ?? false }.map(\.cover))
        XCTAssertTrue(covers.contains(.water), "the pond under it")

        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [[Map3DPoint]] = []
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            // Drawn by the scene itself, one at a time.
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays.append(ring)
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2198 the nearest street's edge \(clear) m away, on \(covers); not drawn \(gone), \(stays.count) drawn within 250 m")
        // The two towers, the dragon and the tiger (ways 81161400, 81161399,
        // 1120989224 and 1120989225).
        let own: [SIMD2<Float>] = [SIMD2(30.65, 3.50), SIMD2(23.52, -16.85), SIMD2(22.28, 0.71), SIMD2(17.60, -8.01)]
        XCTAssertEqual(gone.count, own.count, "its own outlines and no other")
        for middle in own {
            XCTAssertEqual(gone.filter { hypot($0.x - middle.x, $0.y - middle.y) < 1 }.count, 1, "its own outline at \(middle)")
        }
        XCTAssertEqual(stays.count, 60, "the buildings round it")
    }

    /// The level triangles of `model` that hold only corners `where`, a
    /// point every metre or so of them.
    private static func spots(of model: LandmarkMesh, where holds: (Map3DVertex) -> Bool) -> [Map3DVertex] {
        var spots: [Map3DVertex] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
            guard a.nz > 0.9, holds(a), holds(b), holds(c) else { continue }
            let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) {
                    let u = Float(i) / Float(steps), v = Float(j) / Float(steps)
                    var spot = a
                    spot.x += (b.x - a.x) * u + (c.x - a.x) * v
                    spot.y += (b.y - a.y) * u + (c.y - a.y) * v
                    spot.z += (b.z - a.z) * u + (c.z - a.z) * v
                    spots.append(spot)
                }
            }
        }
        return spots
    }

    private static let waterGrid = Result {
        try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
    }

    /// The scene round a landmark in a game begun `east` and `north` metres
    /// from it, and its middle there; its ground as the map draws it,
    /// levelled and let down to its water, with its level sites.
    private static func scene(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> (Map3DScene.Builder, Map3DPoint) {
        let degree = 111_319.49
        let latitude = landmark.latitude + north / degree
        let longitude = landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: latitude, longitude: longitude, half: 300)
        let grid = try waterGrid.get()
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        var world = GameWorld.newGame(anchor: anchor, land: [], water: grid.cells(frame: start, bounds: GameWorld.newGameBounds))
        try world.mapGround()
        frame = try XCTUnwrap(RealWorldFrame(world: world))
        builder = Map3DScene.Builder(originX: builder.originX, originY: builder.originY, region: builder.region, world: world,
                                     heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        builder.state.water.grid = grid
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (builder, builder.point(x: place.x, y: place.y, height: 0))
    }

    /// How far the stretch of road from `a` to `b` is from the plan of
    /// `model`, nothing where it runs through it; a stretch with nothing of
    /// it within 20 m is infinitely far.
    private static func distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>, to model: LandmarkMesh) -> Float {
        let from = Map3DPoint(a.x, 0, -a.y), to = Map3DPoint(b.x, 0, -b.y)
        var least = Float.infinity
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { SIMD2($0.x, $0.y) }
            let low = pointwiseMin(pointwiseMin(corners[0], corners[1]), corners[2]) - 20, high = pointwiseMax(pointwiseMax(corners[0], corners[1]), corners[2]) + 20
            guard min(a.x, b.x) < high.x, max(a.x, b.x) > low.x, min(a.y, b.y) < high.y, max(a.y, b.y) > low.y else { continue }
            let ring = corners.map { Map3DPoint($0.x, 0, -$0.y) }
            if inside(a.x, a.y, ring) { return 0 }
            for k in 0..<3 {
                let c = corners[k], d = corners[(k + 1) % 3]
                if crosses(a, b, c, d) { return 0 }
                least = min(least, Map3DScene.Builder.distance(ring[k], from, to),
                            Map3DScene.Builder.distance(from, ring[k], ring[(k + 1) % 3]), Map3DScene.Builder.distance(to, ring[k], ring[(k + 1) % 3]))
            }
        }
        return least
    }

    private static func crosses(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) -> Bool {
        func side(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ r: SIMD2<Float>) -> Bool { (q.x - p.x) * (r.y - p.y) > (q.y - p.y) * (r.x - p.x) }
        return side(a, b, c) != side(a, b, d) && side(c, d, a) != side(c, d, b)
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
