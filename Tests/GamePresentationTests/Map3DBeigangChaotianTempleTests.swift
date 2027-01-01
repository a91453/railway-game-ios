import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1953: the Lugang Folk Arts Museum, Taipei's North Gate, Tainan's
/// Great South Gate and Beigang's Chaotian Temple, the studio's models: as
/// they were passed, over the very ground they were surveyed on, their walls
/// down into the ground and their courts clear of it wherever the game
/// began, no street through them, the real buildings they are made from not
/// drawn again in them and their neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DBeigangChaotianTempleTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its near model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// How far the far model's box may be inside it.
        let reach: Float
        /// Its highest point over its floor.
        let top: Float
        /// Its floor over the lowest foot of its model, at its middle, and
        /// how far that rises a metre east and north.
        let floor: Float
        let slope: (east: Float, north: Float)
        /// What it is paved with.
        let paving: Set<UInt32>
        /// How near its walls a street's middle comes.
        let street: Float
        /// The outlines of OpenStreetMap's it stands in the place of.
        let gone: Int
        let glass: Set<UInt32>

        /// How far `spot` is over its floor there.
        func up(_ spot: Map3DVertex) -> Float { spot.z - floor - slope.east * spot.x - slope.north * spot.y }
    }

    private static let museum = Model(
        landmark: Map3DLugangFolkArtsMuseum.registration, latitude: 24.054172005, longitude: 120.436194740, near: 5_600, far: 2_194,
        west: -43.71, east: 43.81, south: -41.52, north: 41.51, reach: 0, top: 18.20, floor: 0.25, slope: (0, 0),
        paving: [Map3DPalette.plaza, Map3DPalette.park], street: 8, gone: 6, glass: [Map3DPalette.signBracket])
    // The second not drawn is Taipei Post Office's old outline over the street,
    // which its own model stands for (decision 2524).
    private static let northGate = Model(
        landmark: Map3DTaipeiNorthGate.registration, latitude: 25.0477291, longitude: 121.5112235, near: 5_106, far: 2_194,
        west: -9.70, east: 9.70, south: -8.36, north: 8.36, reach: 0, top: 13.80, floor: 0.25, slope: (0, 0),
        paving: [Map3DPalette.portal], street: 10, gone: 2, glass: [])
    private static let southGate = Model(
        landmark: Map3DTainanSouthGate.registration, latitude: 22.986739, longitude: 120.20348, near: 5_586, far: 2_114,
        west: -59.5, east: 31.0, south: -46.5, north: 32.0, reach: 0, top: 14.79, floor: 1.78, slope: (0.0064, -0.0072),
        paving: [Map3DPalette.plaza, Map3DPalette.park], street: 20, gone: 1, glass: [])
    private static let temple = Model(
        landmark: Map3DBeigangChaotianTemple.registration, latitude: 23.56811, longitude: 120.30467, near: 5_588, far: 2_152,
        west: -21.0, east: 25.15, south: -34.38, north: 30.86, reach: 0.3, top: 18.70, floor: 0.25, slope: (0, 0),
        paving: [Map3DPalette.limestoneWarm, Map3DPalette.terrazzo], street: 5, gone: 22, glass: [])
    private static let all = [museum, northGate, southGate, temple]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it: its box and its highest point. The South Gate's
    /// and the temple's middles are 16 m and 2.7 m from the studio's
    /// origins: registrations left at those would set them that far off.
    func testTheyStandAsSurveyed() throws {
        for item in Self.all {
            let landmark = item.landmark
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: item.latitude, longitudeDegrees: item.longitude)))
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
            let origin = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
            let middle = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
            let shift = (east: Float((middle.x - origin.x) / metre), north: Float(-(middle.y - origin.y) / metre))
            for full in [true, false] {
                let model = item.landmark.model(full: full), name = "\(item.landmark.id) \(full)", within = full ? 0.011 : 0.011 + item.reach
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(item.up).max()), item.top, accuracy: 0.011, name)
            }
        }
    }

    /// The museum's windows are glass, all upright, lit after dark; nothing
    /// of the gates and the temple is.
    func testOnlyTheWindowsAreGlass() {
        for item in Self.all {
            for full in [true, false] {
                let panes = item.landmark.model(full: full).vertices.filter { $0.isWindow }
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 }, item.landmark.id)
                XCTAssertEqual(Set(panes.map(\.color)), item.glass, "\(item.landmark.id) \(full)")
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under them in each
    /// game: at every one of 16 beginnings every foot goes on down into it,
    /// and it is under all they are paved with. Read as the surveys are and
    /// as the map draws it, levelled (decision 737).
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        for item in Self.all {
            let near = item.landmark.model(full: true), models = [near, item.landmark.model(full: false)]
            let clear = Self.spots(of: near) { item.paving.contains($0.color) && abs(item.up($0)) < 0.3 }
            XCTAssertGreaterThan(clear.count, 50, item.landmark.id)
            for drawn in [false, true] {
                var least = Float.infinity, over = -Float.infinity, low = Float.infinity, high = -Float.infinity, fall: Float = 0
                for step in 0..<16 {
                    var (builder, centre) = try Self.scene(item, east: Double(step % 4) * 16, north: Double(step / 4) * 16, drawn: drawn)
                    let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                    let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: item.landmark.sink, deck: nil, registration: item.landmark)
                    XCTAssertNil(footing.plinth, item.landmark.id)
                    let ground = footing.ground
                    var here = (low: Float.infinity, high: -Float.infinity)
                    for foot in models.flatMap(\.vertices) where item.up(foot) < -0.15 {
                        let at = builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y)
                        here = (min(here.low, at), max(here.high, at))
                        least = min(least, at - ground - foot.z)
                    }
                    for spot in clear {
                        over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) - ground - spot.z)
                    }
                    low = min(low, here.low); high = max(high, here.high); fall = max(fall, here.high - here.low)
                }
                print("DECISION-1953 \(item.landmark.id) \(drawn ? "drawn" : "surveyed"): ground \(low) to \(high) m, at most \(fall) m in a game; its feet at least \(least) m in it, it at most \(over) m over its paving")
                XCTAssertGreaterThan(least, 0.1, "\(item.landmark.id): in the air")
                XCTAssertLessThan(over, drawn ? 0 : 0.6, "\(item.landmark.id): the ground over its paving")
            }
        }
    }

    /// No building the game still draws under anything of theirs, their own
    /// outlines not drawn again and nothing else taken from beside them, and
    /// no street through them.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        for item in Self.all {
            let id = item.landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: item.landmark.latitude, longitude: item.landmark.longitude, half: 400)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            let near = item.landmark.model(full: true)
            // Each place once: many corners stand over one another.
            let points = Set([near, item.landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, nearest = Float.infinity
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                var least = Float.infinity
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = SIMD2(Float(a.x), -Float(a.z)), to = SIMD2(Float(b.x), -Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, Map3DPoint(from.x, 0, -from.y), Map3DPoint(to.x, 0, -to.y)) < 250 else { continue }
                    streets += 1
                    least = min(least, Self.distance(from, to, to: near))
                }
                if least < 8 { print("DECISION-1953 \(id): a \(road.kind) road's middle \(least) m away, half \(half) m") }
                nearest = min(nearest, least)
                if road.kind != .service { XCTAssertGreaterThan(least, half, "\(id): on a \(road.kind) road") }
            }
            XCTAssertGreaterThan(nearest, item.street, "\(id): on a street")
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")
            let lakes = map.areas.filter { $0.cover == .water }.flatMap(\.rings).filter { $0.contains { hypot($0.x, $0.z) < 60 } }
            XCTAssertTrue(lakes.isEmpty, "\(id): water of the map's in it")

            builder.target = .near
            let placed = Self.triangles(builder)
            var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 100 else { continue }
                // Drawn by the scene itself, one at a time.
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    gone.append(middle)
                    continue
                }
                stays.append(ring)
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1953 \(id): a street's middle \(nearest) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 100 m")
            XCTAssertEqual(gone.count, item.gone, "\(id): its own outlines and no other")
            XCTAssertGreaterThan(stays.count, 3, id)
            for spot in item.landmark.keeps {
                XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "\(id): the building at \(spot)")
            }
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
    /// from it, and its middle there; `drawn`: its ground as the map draws
    /// it, levelled and let down to its water.
    private static func scene(_ item: Model, east: Double, north: Double, drawn: Bool) throws -> (Map3DScene.Builder, Map3DPoint) {
        let degree = 111_319.49
        let latitude = item.landmark.latitude + north / degree
        let longitude = item.landmark.longitude + east / (degree * cos(item.landmark.latitude * .pi / 180))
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
        let place = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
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
