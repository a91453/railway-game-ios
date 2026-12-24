import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1958: Hsinchu City God Temple and Dajia Jenn Lann Temple, the
/// studio's models of the whole precincts: as they were passed, over the
/// very ground they were surveyed on, their walls down into the ground and
/// their courts clear of it wherever the game began, no street through
/// them, the real buildings they are made from not drawn again in them,
/// their neighbours kept, and none of the map's own temples in their place.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DDajiaJennLannTempleTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its near model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its westernmost highest point, metres east and north of that
        /// origin and over the street.
        let tip: (east: Float, north: Float, up: Float)
        /// How far the far model's box and highest point may be from them.
        let reach: Float
        /// The street over the lowest foot of its model.
        let floor: Float
        /// What its courts are paved with, and how high over the street.
        let paving: UInt32, paved: ClosedRange<Float>
        /// How many real buildings it stands in the place of.
        let gone: Int
        let glass: Set<UInt32>
        /// How far its floors rise a metre east and north.
        var slope: (east: Float, north: Float) = (0, 0)

        /// What the slope adds `x` metres east and `y` north of its middle.
        func lean(_ x: Float, _ y: Float) -> Float { slope.east * x + slope.north * y }
    }

    /// The far model's furnace chimney has fewer corners.
    private static let hsinchu = Model(
        landmark: Map3DHsinchuCityGodTemple.registration, latitude: 24.80445, longitude: 120.96596, near: 5_564, far: 1_854,
        west: -35.53, east: 35.50, south: -33.51, north: 18.94, tip: (13.26, -13.54, 12.05), reach: 0.3, floor: 0.9,
        paving: Map3DPalette.portal, paved: 0.05...0.5, gone: 16, glass: [],
        slope: (0.0025, -0.0033))
    private static let dajia = Model(
        landmark: Map3DDajiaJennLannTemple.registration, latitude: 24.345211146, longitude: 120.623613967, near: 5_592, far: 2_170,
        west: -23.20, east: 22.52, south: -21.47, north: 19.79, tip: (11.78, -4.19, 16.95), reach: 0.05, floor: 0.75,
        paving: Map3DPalette.terrazzo, paved: 0.7...0.9, gone: 3, glass: [Map3DPalette.signBracket])
    private static let all = [hsinchu, dajia]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it: its box, and its highest point (the furnace's
    /// chimney, the pagoda on the main hall's ridge). The registrations are
    /// at the middle of their footprint, Hsinchu's 7.3 m south of the
    /// studio's origin; the models stand where they would at that origin.
    func testTheyStandAsSurveyed() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "taiwan")
            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: item.latitude, longitudeDegrees: item.longitude)))
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
            let origin = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
            let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let shift = (east: Float((middle.x - origin.x) / metre), north: Float(-(middle.y - origin.y) / metre))
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(id) \(full)", within = full ? 0.011 : item.reach
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: within, name)
                let top = try XCTUnwrap(model.vertices.map { $0.z - item.floor - item.lean($0.x, $0.y) }.max())
                let tip = try XCTUnwrap(model.vertices.filter { $0.z - item.floor - item.lean($0.x, $0.y) > top - 0.012 }.min { $0.x < $1.x })
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: within, name)
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: within, name)
                XCTAssertEqual(top, item.tip.up, accuracy: 0.011, name)
            }
        }
    }

    /// The long windows of Dajia's side wings are glass, all upright, lit
    /// after dark; nothing of Hsinchu's is.
    func testOnlyTheWindowsAreGlass() {
        for item in Self.all {
            for full in [true, false] {
                let panes = item.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 }, item.landmark.id)
                XCTAssertEqual(Set(panes.map(\.color)), item.glass, "\(item.landmark.id) \(full)")
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under them in each
    /// game: at every one of 16 beginnings every foot goes on down into it.
    /// As the map draws it, levelled (decision 737), it is under all their
    /// courts are paved with; read as the surveys are, over Hsinchu's (0.1 m
    /// over the street) by no more than a step.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            let feet = [near, landmark.model(full: false)].flatMap { $0.vertices.filter { $0.z < item.floor - 0.4 } }
            XCTAssertGreaterThan(feet.count, 10, id)
            let courts = Self.spots(of: near) { $0.color == item.paving && item.paved.contains($0.z - item.floor - item.lean($0.x, $0.y)) }
            XCTAssertGreaterThan(courts.count, 300, id)
            for drawn in [false, true] {
                var least = Float.infinity, over = -Float.infinity
                for step in 0..<16 {
                    var (builder, centre) = try Self.scene(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16, drawn: drawn)
                    let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                    let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                    XCTAssertNil(footing.plinth, id)
                    for foot in feet {
                        least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z)
                    }
                    for spot in courts {
                        over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) - footing.ground - spot.z)
                    }
                }
                print("DECISION-1958 \(id) \(drawn ? "drawn" : "surveyed"): its feet at least \(least) m in the ground, the ground at most \(over) m over its courts")
                XCTAssertGreaterThan(least, 0.1, "\(id): in the air")
                XCTAssertLessThan(over, drawn ? 0 : 0.15, "\(id): the ground over its courts")
            }
        }
    }

    /// No building the game still draws under anything of theirs (one corner
    /// of the eaves at Hsinchu's back is 0.24 m into the shops beside it,
    /// its wall 0.04 m), their own outlines not drawn again and nothing
    /// else taken from beside them, not even the shops south of Hsinchu's; no
    /// street through them, and no temple of the map's own (``RealTemples``
    /// has one at each) drawn in them.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let temples = try RealTemples(data: Data(contentsOf: base.appendingPathComponent("taiwan_temples.json")))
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

            let mapped = temples.temples.filter { temple in
                let place = frame.worldPosition(latitude: temple.latitude, longitude: temple.longitude)
                let point = builder.point(x: place.x, y: place.y, height: 0)
                return hypot(point.x, point.z) < 40
            }
            XCTAssertEqual(mapped.count, 1, id)
            var alone = builder
            XCTAssertTrue(alone.addTemples(RealTemples(temples: mapped), frame: frame, clearOf: []).isEmpty, "\(id): the map's own temple in it")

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
                    gone.append(middle)
                    continue
                }
                stays.append(ring)
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) && Self.edge($0, ring) > 0.3 }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1958 \(id): the nearest street's edge \(clear) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 250 m")
            XCTAssertEqual(gone.count, item.gone, "\(id): its own outlines and no other")
            XCTAssertGreaterThan(stays.count, 3, id)
            for spot in landmark.keeps {
                XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "\(id): the building at \(spot)")
            }
        }
    }

    /// How far a place is from the outline `ring`.
    private static func edge(_ point: SIMD2<Float>, _ ring: [Map3DPoint]) -> Float {
        zip(ring, ring.dropFirst() + ring.prefix(1)).map { Map3DScene.Builder.distance(Map3DPoint(point.x, 0, -point.y), $0, $1) }.min() ?? 0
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
    /// from it, and its middle there; `drawn`: its ground as the map draws
    /// it, levelled and let down to its water.
    private static func scene(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double, drawn: Bool) throws -> (Map3DScene.Builder, Map3DPoint) {
        let degree = 111_319.49
        let latitude = landmark.latitude + north / degree
        let longitude = landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: latitude, longitude: longitude, half: 300)
        if drawn {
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
        }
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
