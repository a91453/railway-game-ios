import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1948: the National Kaohsiung Center for the Arts, the National
/// Taichung Theater and the Tainan Judicial Museum, the studio's models: as
/// they were passed, over the very ground they were surveyed on, their walls
/// down into the ground and their floors clear of it wherever the game
/// began, no street under them, the real buildings they are made from not
/// drawn again in them, their neighbours kept, and the theater's fountain
/// where OpenStreetMap has it, with no water of the map's own to flicker.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DTainanJudicialMuseumTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its near model, metres east and north of that origin,
        /// and how far inside it the far one's may stay.
        let west: Float, east: Float, south: Float, north: Float, reach: Float
        /// Its highest point, metres east and north of that origin and over
        /// its floor.
        let tip: (east: Float, north: Float, up: Float)
        /// Its floor over the lowest foot of its model, at its middle, and
        /// how far that rises a metre east and north.
        let floor: Float
        let slope: (east: Float, north: Float)
        let glass: Set<UInt32>
        /// How many real buildings it is made from.
        let outlines: Int
        /// How far a street's edge, as the map draws it, may go under it.
        let verge: Float

        /// What the slope adds `x` metres east and `y` north of its middle.
        func lean(_ x: Float, _ y: Float) -> Float { slope.east * x + slope.north * y }
    }

    private static let kaohsiung = Model(
        landmark: Map3DWeiwuying.registration, latitude: 22.6229169, longitude: 120.3423926, near: 5_596, far: 2_032,
        west: -132.24, east: 132.24, south: -113.02, north: 113.02, reach: 0, tip: (10.96, 25.01, 39.50), floor: 0.25,
        slope: (0, 0), glass: [Map3DPalette.signBracket], outlines: 1, verge: 0.95)
    private static let taichung = Model(
        landmark: Map3DTaichungOpera.registration, latitude: 24.1629319, longitude: 120.6405109, near: 5_468, far: 2_110,
        west: -62.18, east: 105.51, south: -88.61, north: 70.16, reach: 0.02, tip: (21.26, 27.26, 36.50), floor: 2.27,
        slope: (0.0097, 0.0085), glass: [Map3DPalette.paneSky], outlines: 1, verge: 0)
    /// The far model leaves the back stair of a wing out, 0.74 m deep.
    private static let tainan = Model(
        landmark: Map3DTainanJudicialMuseum.registration, latitude: 22.989304, longitude: 120.201029, near: 5_592, far: 2_030,
        west: -57.80, east: 82.63, south: -28.30, north: 31.43, reach: 0.74, tip: (17.90, 5.30, 22.95), floor: 1.56,
        slope: (0.0085, -0.0025), glass: [Map3DPalette.paneSky], outlines: 1, verge: 0)
    private static let all = [kaohsiung, taichung, tainan]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it, near and far: its box, and its highest point (a
    /// crest of the roof, the stage tower, the gold ball). The theater's
    /// middle is 23.5 m from the studio's origin, its plaza with it, the
    /// museum's 12.5 m: a registration left at those would set them that
    /// far off.
    func testTheyStandAsSurveyed() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "taiwan")
            let shift = try Self.shift(item)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(id) \(full)", within: Float = full ? 0.01 : 0.01 + item.reach
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: within, name)
                let ups = model.vertices.map { $0.z - item.floor - item.lean($0.x, $0.y) }
                XCTAssertEqual(try XCTUnwrap(ups.max()), item.tip.up, accuracy: 0.02, name)
                guard full else { continue }
                let tip = try XCTUnwrap(zip(model.vertices, ups).filter { $0.1 > item.tip.up - 0.02 }.map(\.0).min { $0.x < $1.x })
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: 0.02, name)
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: 0.02, name)
            }
        }
    }

    /// Their windows are glass, all upright though two of them lean with the
    /// ground, lit after dark, and nothing else is.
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
    /// game: at every one of 16 beginnings the foot of every wall, or of the
    /// base under it, goes on down into it. As the map draws it, levelled
    /// (decision 737), it is under all of the theater's plaza, the center's
    /// and the museum's floors; read as the surveys are, over them by no
    /// more than a step.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            let models = [near, landmark.model(full: false)]
            let floor = Self.spots(of: near) { abs($0.z - item.floor - item.lean($0.x, $0.y)) < 0.35 }
            XCTAssertGreaterThan(floor.count, 100, id)
            for drawn in [false, true] {
                var least = Float.infinity, over = -Float.infinity
                for step in 0..<16 {
                    var (builder, centre) = try Self.scene(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16, drawn: drawn)
                    let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                    let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                    XCTAssertEqual(footing.plinth != nil, landmark.plinth != nil, id)
                    let base = footing.plinth.map { $0.bottom } ?? .infinity
                    for foot in models.flatMap(\.vertices) where foot.z < item.floor - 0.2 + item.lean(foot.x, foot.y) {
                        least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - min(foot.z, base))
                    }
                    for spot in floor {
                        over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) - footing.ground - spot.z)
                    }
                }
                print("DECISION-1948 \(id) \(drawn ? "drawn" : "surveyed"): its feet at least \(least) m in the ground, the ground at most \(over) m over its floor")
                XCTAssertGreaterThan(least, 0.1, "\(id): in the air")
                XCTAssertLessThan(over, drawn ? 0 : 0.6, "\(id): the ground over its floor")
            }
        }
    }

    /// The theater's fountain is OpenStreetMap's (way 889455387): its stone
    /// rim and its water within a centimetre of where the studio laid them,
    /// and so the rim within 0.3 m of the outline as the game places it. The
    /// base map has no water of its own there to flicker through the
    /// model's; should a later one bring it, this says so.
    func testTheFountainIsWhereTheMapHasIt() throws {
        let item = Self.taichung, landmark = item.landmark, shift = try Self.shift(item)
        for full in [true, false] {
            let model = landmark.model(full: full)
            func box(_ colour: UInt32, _ up: Float) throws -> [Float] {
                let spots = model.vertices.filter {
                    $0.color == colour && $0.nz > 0.9 && abs($0.z - item.floor - item.lean($0.x, $0.y) - up) < 0.02
                        && hypot($0.x + shift.east - 66, $0.y + shift.north + 19) < 30
                }
                let xs = spots.map { $0.x + shift.east }, ys = spots.map { $0.y + shift.north }
                return [try XCTUnwrap(xs.min()), try XCTUnwrap(xs.max()), try XCTUnwrap(ys.min()), try XCTUnwrap(ys.max())]
            }
            let rim = try box(Map3DPalette.officeWalls[2], 0.42), water = try box(Map3DPalette.water, 0.22)
            for (found, laid) in zip(rim, [48.90, 84.16, -34.15, -2.68] as [Float]) { XCTAssertEqual(found, laid, accuracy: 0.011) }
            // The far model's pool has half the corners.
            for (found, laid) in zip(water, [55.64, 81.18, -30.30, -8.57] as [Float]) { XCTAssertEqual(found, laid, accuracy: full ? 0.011 : 0.31) }
            let west = try Self.metres(item, latitude: item.latitude, longitude: 120.6409927), east = try Self.metres(item, latitude: item.latitude, longitude: 120.6413394)
            let south = try Self.metres(item, latitude: 24.1626234, longitude: item.longitude), north = try Self.metres(item, latitude: 24.1629073, longitude: item.longitude)
            for (found, mapped) in zip(rim, [west.east, east.east, south.north, north.north]) { XCTAssertEqual(found, mapped, accuracy: 0.3) }
        }
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let lakes = map.areas.filter { $0.cover == .water }.flatMap(\.rings)
        XCTAssertFalse(lakes.isEmpty, "the measure: the region has water")
        XCTAssertFalse(lakes.contains { $0.contains { hypot($0.x, $0.z) < 120 } }, "a pool of the map's under the theater's plaza")
    }

    /// No building the game still draws and no street under anything of
    /// theirs, their own outlines not drawn again, and nothing else taken
    /// from beside them, not even the two buildings that touch the museum's
    /// back (one of them relation 7598521). The lane round the center (way 1430525736, drawn
    /// 5 m wide, wider than it is) runs 1.6 m off its paving: its near edge
    /// goes 0.9 m under it, as it did under the model before.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            // Each place once: many corners stand over one another.
            let points = Set([true, false].flatMap { landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 250 else { continue }
                    streets += 1
                    let least = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                    XCTAssertGreaterThan(least, half - item.verge, "\(id): on a \(road.kind) road")
                }
            }
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")

            builder.target = .near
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
                    // The National Museum of Modern Art, 128 m off the
                    // judicial museum, is a landmark of its own.
                    if hypot(middle.x, middle.z) < 110 { gone.append(middle) }
                    continue
                }
                stays.append(ring)
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1948 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 200 m")
            XCTAssertEqual(gone.count, item.outlines, "\(id): its own outlines and no other")
            XCTAssertGreaterThan(stays.count, 0, id)
            for spot in landmark.keeps {
                XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "\(id): the building at \(spot)")
            }
        }
    }

    /// Where a place is, metres east and north of the studio's origin, as
    /// the game lays it in a new game begun at that origin.
    private static func metres(_ item: Model, latitude: Double, longitude: Double) throws -> (east: Float, north: Float) {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: item.latitude, longitudeDegrees: item.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
        let place = frame.worldPosition(latitude: latitude, longitude: longitude)
        return (Float((place.x - origin.x) / metre), Float(-(place.y - origin.y) / metre))
    }

    /// How far the middle of its model is from the studio's origin.
    private static func shift(_ item: Model) throws -> (east: Float, north: Float) {
        try metres(item, latitude: item.landmark.latitude, longitude: item.landmark.longitude)
    }

    /// The level triangles of `model` that hold only corners `where`, a
    /// point every two metres or so of them.
    private static func spots(of model: LandmarkMesh, where holds: (Map3DVertex) -> Bool) -> [Map3DVertex] {
        var spots: [Map3DVertex] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
            guard a.nz > 0.9, holds(a), holds(b), holds(c) else { continue }
            let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)) / 2))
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
