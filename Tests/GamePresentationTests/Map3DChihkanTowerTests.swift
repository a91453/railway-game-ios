import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2189: Chihkan Tower's whole precinct, the studio's second model:
/// as it was passed, over the very ground it was surveyed on (its two halls
/// on their OpenStreetMap outlines), leaning with its ground, every wall down
/// into it and no lawn or path under it wherever the game began, no street
/// through it, and of the real buildings only its own six not drawn again.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DChihkanTowerTests: XCTestCase {
    private typealias Box = (west: Float, east: Float, south: Float, north: Float)
    private static let landmark = Map3DChihkanTower.registration
    /// The studio's origin, midway between the two halls, from which it
    /// measured everything.
    private static let origin = (latitude: 22.9975554, longitude: 120.2026125)
    /// Its box, metres east and north of that origin.
    private static let box: Box = (-44.54, 25.01, -70.74, 43.99)
    /// The garden over the lowest foot of the model at its middle, and how
    /// far it rises a metre east and north.
    private static let floor: Float = 1.83, slope: (east: Float, north: Float) = (0.0127, -0.006)
    /// What the slope adds `x` metres east and `y` north of its middle.
    private static func lean(_ x: Float, _ y: Float) -> Float { slope.east * x + slope.north * y }
    /// How high a spot of the model stands over its garden's level.
    private static func up(_ spot: Map3DVertex) -> Float { spot.z - floor - lean(spot.x, spot.y) }

    /// Every triangle kept, and each model within a centimetre or two of
    /// where the studio measured it, but for its lean: its box, the tips of
    /// its ridges, and the two halls' upper roofs in the middle of their
    /// OpenStreetMap outlines (ways 561994807 and 183052614). It is
    /// registered at the middle of its footprint, 16.6 m from the studio's
    /// origin between the halls; it stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: Self.origin.latitude, longitudeDegrees: Self.origin.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let shift = SIMD3(Float((middle.x - origin.x) / metre), Float(-(middle.y - origin.y) / metre), 0)
        print("DECISION-2189 the middle \(shift) from the studio's origin")
        for full in [true, false] {
            let model = landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, full ? 8_478 : 3_546, "\(full)")
            let points = model.vertices.map { SIMD3($0.x, $0.y, Self.up($0)) + shift }
            func reach(_ spots: [SIMD3<Float>]) throws -> Box {
                (try XCTUnwrap(spots.map(\.x).min()), try XCTUnwrap(spots.map(\.x).max()),
                 try XCTUnwrap(spots.map(\.y).min()), try XCTUnwrap(spots.map(\.y).max()))
            }
            let whole = try reach(points)
            XCTAssertEqual(whole.west, Self.box.west, accuracy: 0.03, "\(full)")
            XCTAssertEqual(whole.east, Self.box.east, accuracy: 0.03, "\(full)")
            XCTAssertEqual(whole.south, Self.box.south, accuracy: 0.03, "\(full)")
            XCTAssertEqual(whole.north, Self.box.north, accuracy: 0.03, "\(full)")
            XCTAssertEqual(try XCTUnwrap(points.map(\.z).max()), 16.42, accuracy: 0.02, "\(full)")
            for (name, east, north) in [("Haishen Temple", Float(-4.70), Float(-8.65)), ("Wenchang Pavilion", 4.68, 8.64)] {
                let roof = try reach(points.filter { $0.z > 9 && ($0.y < 0) == (north < 0) })
                XCTAssertEqual((roof.west + roof.east) / 2, east, accuracy: 0.05, "\(name) \(full)")
                XCTAssertEqual((roof.south + roof.north) / 2, north, accuracy: 0.05, "\(name) \(full)")
            }
            // No glass, nothing lit after dark.
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "\(full)")
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under the precinct
    /// in each game: at every one of 16 beginnings, as the map draws it,
    /// levelled (decision 737), the foot of every wall is in it, and neither
    /// it nor a park laid on it comes over a lawn, a path or the pond.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark, near = landmark.model(full: true)
        let models = [near, landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { Self.up($0) < -1 } }
        XCTAssertGreaterThan(feet.count, 80)
        let paving = models.flatMap { Self.spots(of: $0) { (0.05...0.45).contains(Self.up($0)) } }
        XCTAssertGreaterThan(paving.count, 8_000)
        var least = Float.infinity, over = -Float.infinity
        for step in 0..<16 {
            var (builder, centre) = try Self.scene(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
            let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
            XCTAssertNil(footing.plinth)
            for foot in feet {
                least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z)
            }
            for spot in paving {
                over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) + Map3DScene.Builder.lift(of: .park) - footing.ground - spot.z)
            }
        }
        print("DECISION-2189 its feet at least \(least) m in the ground, the ground and a park on it at most \(over) m over its paving")
        XCTAssertGreaterThan(least, 0.3, "in the air")
        XCTAssertLessThan(over, -0.02, "the ground over its paving")
    }

    /// Of the real buildings, its own six not drawn again and no other left
    /// out, none of the others under anything of it, and no street through
    /// it.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let landmark = Self.landmark
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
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
        XCTAssertFalse(covers.contains(.water), "water under it")

        // The base map's park round it gets no playground, tree or bench on
        // its lawns, in the middle or in any corner.
        XCTAssertTrue(covers.contains(.park), "the park round it")
        for spot in [SIMD2<Float>(0, 0), SIMD2(-15, -40), SIMD2(10, -40), SIMD2(18, 5), SIMD2(17, 25)] {
            let foot = Map3DPoint(spot.x, 0, -spot.y)
            XCTAssertTrue(builder.state.landmarks.propFreePlans.contains { $0.covers(foot) }, "a playground at \(spot)")
        }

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
        print("DECISION-2189 the nearest street's edge \(clear) m away, on \(covers); not drawn \(gone), \(stays.count) drawn within 250 m")
        // The Haishen Temple, the Wenchang Pavilion, the academy's gate hall,
        // the shop, the small house and the ticket hut (ways 561994807,
        // 183052614, 561994806, 561994803, 1382010181 and 561994811).
        let own: [SIMD2<Float>] = [SIMD2(5.1, 4.7), SIMD2(14.6, 22.1), SIMD2(-7.6, 42.4), SIMD2(12.1, -29.1), SIMD2(-28.0, -24.1), SIMD2(-3.7, -48.2)]
        XCTAssertEqual(gone.count, own.count, "its own outlines and no other")
        for middle in own {
            XCTAssertEqual(gone.filter { hypot($0.x - middle.x, $0.y - middle.y) < 1 }.count, 1, "its own outline at \(middle)")
        }
        XCTAssertGreaterThanOrEqual(stays.count, 480, "the buildings round it")
        for spot in landmark.keeps {
            XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "the building at \(spot)")
        }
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
    /// levelled and let down to its water.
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
        builder.levelGround(under: world.railwaySnapshot())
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
