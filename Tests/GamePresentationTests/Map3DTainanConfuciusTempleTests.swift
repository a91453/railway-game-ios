import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1969: the Taipei Music Center's concert hall and Tainan's
/// Confucius Temple, the studio's models: as they were passed, over the
/// very ground they were surveyed on (the temple's main hall and its
/// Wenchang Pavilion too), leaning with their ground, every wall down into
/// it wherever the game began, no street through them, the real buildings
/// they are made from not drawn again in them, and their neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DTainanConfuciusTempleTests: XCTestCase {
    private typealias Box = (west: Float, east: Float, south: Float, north: Float)
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// Its box, metres east and north of that origin.
        let box: Box
        /// Its highest point, metres east and north of that origin and over
        /// the street.
        let tip: (east: Float, north: Float, up: Float)
        /// The street at its middle over the lowest foot of its model.
        let floor: Float
        /// How far its floors rise a metre east and north.
        let slope: (east: Float, north: Float)
        /// Buildings that stand apart in it: a box nothing else of it
        /// reaches into, and the box each fills there, near and far.
        let parts: [(name: String, round: Box, near: Box, far: Box)]
        /// How many real buildings it stands in the place of, and at least
        /// how many round it are drawn still.
        let gone: Int, stay: Int

        /// What the slope adds `x` metres east and `y` north of its middle.
        func lean(_ x: Float, _ y: Float) -> Float { slope.east * x + slope.north * y }
    }

    private static let hall = Model(
        landmark: Map3DTaipeiMusicCenter.registration, latitude: 25.0527429, longitude: 121.5983891, near: 4_158, far: 1_062,
        box: (-59.65, 59.99, -60.61, 59.67), tip: (37.13, 5.06, 35.5), floor: 0.74, slope: (0, -0.004),
        parts: [], gone: 1, stay: 60)
    private static let temple = Model(
        landmark: Map3DTainanConfuciusTemple.registration, latitude: 22.9905277, longitude: 120.2040912, near: 4_194, far: 1_800,
        box: (-33.19, 62.88, -82.36, 26.23), tip: (46.05, 13.8, 13.8), floor: 1.27, slope: (0.0117, 0.0052),
        parts: [
            (name: "the main hall", round: (-10.5, 10.5, -17, 11.8), near: (-7.38, 7.34, -14.26, 11.46), far: (-7.32, 7.28, -14.26, 11.40)),
            (name: "the Wenchang Pavilion", round: (38, 51, 9, 21.5), near: (41.55, 50.55, 9.30, 18.30), far: (41.55, 50.55, 9.30, 18.30)),
        ], gone: 14, stay: 250)
    private static let all = [hall, temple]

    /// Every triangle kept, and each model within a centimetre or two of
    /// where the studio measured it, but for its lean: its box, its highest
    /// point, and the temple's main hall and Wenchang Pavilion. The temple is
    /// registered at the middle of its footprint, 31.7 m from the studio's
    /// origin in the main hall; it stands where it would at that origin.
    func testTheyStandAsSurveyed() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "taiwan")
            let shift = try Self.shift(item)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let points = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - item.floor - item.lean($0.x, $0.y)) }
                func check(_ spots: [SIMD3<Float>], _ box: Box, _ name: String) throws {
                    XCTAssertEqual(try XCTUnwrap(spots.map(\.x).min()), box.west, accuracy: 0.02, name)
                    XCTAssertEqual(try XCTUnwrap(spots.map(\.x).max()), box.east, accuracy: 0.02, name)
                    XCTAssertEqual(try XCTUnwrap(spots.map(\.y).min()), box.south, accuracy: 0.02, name)
                    XCTAssertEqual(try XCTUnwrap(spots.map(\.y).max()), box.north, accuracy: 0.02, name)
                }
                try check(points, item.box, name)
                for part in item.parts {
                    let own = points.filter { $0.x > part.round.west && $0.x < part.round.east && $0.y > part.round.south && $0.y < part.round.north }
                    try check(own, full ? part.near : part.far, "\(name): \(part.name)")
                }
                let tip = try XCTUnwrap(points.max { $0.z < $1.z })
                XCTAssertEqual(tip.x, item.tip.east, accuracy: 0.02, name)
                XCTAssertEqual(tip.y, item.tip.north, accuracy: 0.02, name)
                XCTAssertEqual(tip.z, item.tip.up, accuracy: 0.02, name)
                // The hall's glass all leans, which the map draws as glass
                // only upright; neither is lit after dark.
                XCTAssertTrue(model.vertices.allSatisfy { !$0.isWindow }, name)
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under them in each
    /// game: at every one of 16 beginnings, as the map draws it, levelled
    /// (decision 737), every part that goes below the street reaches down
    /// into it, and it covers no more than the edge of their lowest steps.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            let models = [near, landmark.model(full: false)]
            func up(_ spot: Map3DVertex) -> Float { spot.z - item.floor - item.lean(spot.x, spot.y) }
            let feet = models.flatMap { $0.vertices.filter { up($0) < -0.05 } }
            XCTAssertGreaterThan(feet.count, 1_000, id)
            // Its steps and terraces: what lies level at a man's knee or lower.
            let steps = Self.spots(of: near) { up($0) > 0.1 && up($0) < 0.65 }
            XCTAssertGreaterThan(steps.count, 10, id)
            var least = Float.infinity, over = -Float.infinity
            for step in 0..<16 {
                var (builder, centre) = try Self.scene(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                XCTAssertNil(footing.plinth, id)
                for foot in feet {
                    least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z)
                }
                for spot in steps {
                    over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) - footing.ground - spot.z)
                }
            }
            print("DECISION-1969 \(id): its feet at least \(least) m in the ground, the ground at most \(over) m over its steps")
            XCTAssertGreaterThan(least, 0.05, "\(id): in the air")
            XCTAssertLessThan(over, -0.05, "\(id): the ground over its steps")
        }
    }

    /// No building the game still draws under anything of theirs, their own
    /// outlines not drawn again and nothing else taken from beside them, no
    /// street through them.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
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
                    clear = min(clear, Self.distance(from, to, to: near) - half)
                }
            }
            XCTAssertGreaterThan(clear, 0, "\(id): on a street")
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")
            // The base map has neither the temple's pond nor the walkways to
            // the hall's terrace; should a later one bring them, this says so.
            XCTAssertFalse(map.areas.contains { $0.cover == .water && $0.rings.contains { $0.contains { hypot($0.x, $0.z) < 90 } } }, "\(id): water by it")
            XCTAssertFalse(map.bridges.contains { $0.points.contains { hypot($0.x, $0.z) < 100 } }, "\(id): a bridge by it")

            builder.target = .near
            let placed = Self.triangles(builder)
            var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 250 else { continue }
                // Drawn by the scene itself, one at a time.
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    // (The Hayashi department store, 238 m from the temple, and
                    // the National Museum of Taiwan Literature, decision 2473,
                    // whose conservation centre is 99 m north of it, are
                    // landmarks of their own.)
                    if hypot(middle.x, middle.z) < 90 { gone.append(middle) }
                    continue
                }
                stays.append(ring)
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1969 \(id): the nearest street's edge \(clear) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 250 m")
            XCTAssertEqual(gone.count, item.gone, "\(id): its own outlines and no other")
            XCTAssertGreaterThanOrEqual(stays.count, item.stay, "\(id): the buildings round it")
            for spot in landmark.keeps {
                XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "\(id): the building at \(spot)")
            }
        }
    }

    /// How far its registered place is from the studio's origin, metres
    /// east and north, as the game lays them.
    private static func shift(_ item: Model) throws -> (east: Float, north: Float) {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: item.latitude, longitudeDegrees: item.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
        let middle = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
        return (Float((middle.x - origin.x) / metre), Float(-(middle.y - origin.y) / metre))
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
