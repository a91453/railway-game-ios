import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1940: the Lanyang Museum, Eluanbi Lighthouse and the National
/// Museum of Marine Biology and Aquarium, the studio's models: as they were
/// passed, over the very ground they were surveyed on, their walls down into
/// the ground and their entrances clear of it wherever the game began, no
/// street under them, the real buildings they are made from not drawn again
/// in them, their neighbours kept, and the aquarium's pool over the water
/// the map draws there.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DLanyangMuseumTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its westernmost highest point, metres east and north of that
        /// origin and over its floor.
        let tip: (east: Float, north: Float, up: Float)
        /// Its floor over the lowest foot of its model, at its middle, and
        /// how far that rises a metre east and north.
        let floor: Float
        let slope: (east: Float, north: Float)
        let glass: Set<UInt32>
        /// Where one goes in, metres east and north of the studio's origin.
        let doors: [(east: Float, north: Float)]
        /// How many real buildings it is made from.
        let outlines: Int

        /// What the slope adds `x` metres east and `y` north of its middle.
        func lean(_ x: Float, _ y: Float) -> Float { slope.east * x + slope.north * y }
    }

    private static let museum = Model(
        landmark: Map3DLanyangMuseum.registration, latitude: 24.8686884, longitude: 121.8326326, near: 2_950, far: 1_284,
        west: -86.42, east: 51.55, south: -37.13, north: 60.64, tip: (43.98, -27.21, 31.20), floor: 8.74,
        slope: (-0.029, 0.0142), glass: [Map3DPalette.breezyBlue], doors: [(47, -11), (-31, -31)], outlines: 1)
    /// Its doors: the tower's, the gate's, the hall's and the dormitory's.
    private static let lighthouse = Model(
        landmark: Map3DEluanbiLighthouse.registration, latitude: 21.9022361, longitude: 120.8526589, near: 5_596, far: 1_986,
        west: -30.79, east: 30.56, south: -41.78, north: 13.88, tip: (-0.05, 0, 22.91), floor: 4.58,
        slope: (0.066, 0.0215), glass: [], doors: [(0, -4), (0, -41), (-13, -25), (17, -4)], outlines: 5)
    private static let aquarium = Model(
        landmark: Map3DNmmbaAquarium.registration, latitude: 22.0463270, longitude: 120.6967354, near: 5_538, far: 2_196,
        west: -70.91, east: 108.88, south: -96.53, north: 100.09, tip: (-31.69, 71.53, 17.93), floor: 4.71,
        slope: (0.004, 0.003), glass: [Map3DPalette.slateRoofTile], doors: [(46, 5)], outlines: 3)
    private static let all = [museum, lighthouse, aquarium]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it, near and far: its box, and its highest point (the
    /// museum's south-eastern corner, the lighthouse's vane, the aquarium's
    /// northern roof). Their middles are up to 21 m from the studio's
    /// origins: a registration left at those would set them that far off.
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
                let model = landmark.model(full: full), name = "\(id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: 0.01, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: 0.01, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: 0.01, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: 0.01, name)
                let ups = model.vertices.map { $0.z - item.floor - item.lean($0.x, $0.y) }
                XCTAssertEqual(try XCTUnwrap(ups.max()), item.tip.up, accuracy: 0.02, name)
                let tip = try XCTUnwrap(zip(model.vertices, ups).filter { $0.1 > item.tip.up - 0.02 }.map(\.0).min { $0.x < $1.x })
                // The vane's far tip is a thicker rod.
                let reach: Float = item.outlines == 5 ? 0.2 : 0.02
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: reach, name)
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: reach, name)
            }
        }
    }

    /// The museum's windows and the aquarium's glass fronts are glass, all
    /// upright though their floors lean with the ground, lit after dark,
    /// and nothing else is; the lighthouse's lantern is a lamp, not a
    /// window (decision 2242).
    func testOnlyTheWindowsAreGlass() {
        for item in Self.all {
            for full in [true, false] {
                let panes = item.landmark.model(full: full).vertices.filter { $0.isWindow }
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 }, item.landmark.id)
                XCTAssertEqual(Set(panes.map(\.color)), item.glass, "\(item.landmark.id) \(full)")
            }
        }
        for full in [true, false] {
            let lamps = Map3DEluanbiLighthouse.registration.model(full: full).vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertEqual(Set(lamps.map(\.color)), [Map3DPalette.officeWalls[0]], "\(full)")
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under them in each
    /// game: at every one of 16 beginnings the foot of every wall goes on
    /// down into it, and it is under their doors and over none of the
    /// aquarium's floors. Read as the surveys are and as the map draws it,
    /// levelled (decision 737) and let down to the sea and the harbour
    /// beside them (decision 1057), where the museum's ground falls most.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            let shift = Self.shift(item)
            let feet = [near, landmark.model(full: false)].map { model in
                model.vertices.filter { $0.z - item.lean($0.x, $0.y) < item.floor - 1 }
            }
            for part in feet { XCTAssertGreaterThan(part.count, 20, id) }
            var clear = item.doors.map { ($0.east - shift.east, $0.north - shift.north) }
            if item.outlines == 3 { clear += feet[0].map { ($0.x, $0.y) } }
            for drawn in [false, true] {
                var least = Float.infinity, over = -Float.infinity
                for step in 0..<16 {
                    var (builder, centre) = try Self.scene(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16, drawn: drawn)
                    let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                    let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                    XCTAssertNil(footing.plinth, id)
                    for foot in feet.joined() {
                        least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z)
                    }
                    for (x, y) in clear {
                        over = max(over, builder.drawnGround(x: centre.x + x, z: centre.z - y) - footing.ground - item.floor - item.lean(x, y))
                    }
                }
                print("DECISION-1940 \(id) \(drawn ? "drawn" : "surveyed"): its feet at least \(least) m in the ground, the ground at most \(over) m over its floor")
                XCTAssertGreaterThan(least, 0.1, "\(id): in the air")
                // By the harbour the ground at the museum's back door is up
                // to 0.66 m over its sill, in one beginning of the 16.
                XCTAssertLessThan(over, drawn && item.outlines == 1 ? 0.7 : 0.3, "\(id): the ground over its doors")
            }
        }
    }

    /// The Whale Plaza's pool is a lake of the map's too (way 217847908):
    /// wherever the game began, its water lies over the map's, clear enough
    /// that the two do not flicker through one another.
    func testTheWhalesSwimOverTheMapsWater() throws {
        let item = Self.aquarium, landmark = item.landmark, model = landmark.model(full: true), shift = Self.shift(item)
        // The pool's middle is 89.85 m east and 11.00 m north of the
        // studio's origin; the roofs share its colour, high over it.
        let water = model.vertices.filter {
            $0.color == Map3DPalette.water && $0.nz > 0.9 && $0.z - item.floor - item.lean($0.x, $0.y) < 1
                && hypot($0.x + shift.east - 89.85, $0.y + shift.north - 11) < 25
        }
        XCTAssertGreaterThan(water.count, 5)
        var least = Float.infinity
        for drawn in [false, true] {
            for step in 0..<16 {
                var (builder, centre) = try Self.scene(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16, drawn: drawn)
                let foot = builder.drawnGround(x: centre.x, z: centre.z) - landmark.sink
                for v in water {
                    least = min(least, foot + v.z - builder.drawnGround(x: centre.x + v.x, z: centre.z - v.y) - Map3DScene.Builder.lift(of: .water))
                }
            }
        }
        print("DECISION-1940 the pool's water at least \(least) m over the map's")
        XCTAssertGreaterThan(least, 0.1)
    }

    /// No building the game still draws and no street's roadway under
    /// anything of theirs, their own outlines not drawn again, and nothing
    /// else taken from beside them.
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
                    XCTAssertGreaterThan(least, half, "\(id): on a \(road.kind) road")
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
                    gone.append(middle)
                    continue
                }
                stays.append(ring)
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1940 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 200 m")
            XCTAssertEqual(gone.count, item.outlines, "\(id): its own outlines and no other")
            // Nothing but the harbour stands near the museum.
            XCTAssertGreaterThan(stays.count, item.outlines == 1 ? -1 : 3, id)
            for spot in landmark.keeps {
                XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "\(id): the building at \(spot)")
            }
        }
    }

    /// How far the middle of its model is from the studio's origin, metres
    /// east and north, by its registration.
    private static func shift(_ item: Model) -> (east: Float, north: Float) {
        let degree = 111_319.49
        return (Float((item.landmark.longitude - item.longitude) * degree * cos(item.latitude * .pi / 180)),
                Float((item.landmark.latitude - item.latitude) * degree))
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
