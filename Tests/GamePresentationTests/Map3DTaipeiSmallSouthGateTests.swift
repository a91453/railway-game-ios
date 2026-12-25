import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2033: Taipei's Small South Gate, the studio's model in place of
/// the one built in code: as it was passed, over the very ground it was
/// surveyed on, its tablet to the south, its base down into the ground and
/// neither the ground nor the pavements of the streets round it over its
/// island wherever the game began, no street through it, the building it is
/// made from not drawn again in it, and nothing round the roundabout taken
/// away. (`Map3DLandmarkRegistryTests` holds its hashes, size and budget.)
final class Map3DTaipeiSmallSouthGateTests: XCTestCase {
    private static let landmark = Map3DTaipeiSmallSouthGate.registration
    /// The studio's street, over the lowest foot of its model.
    private static let street: Float = 2.00

    /// How high a point of its model is over the studio's street.
    private static func up(_ point: Map3DVertex) -> Float { point.z - street }

    /// Every triangle kept, and the model within 2 cm of where the studio
    /// measured it: its box, the ends of its ridge, the lawn of its island,
    /// and its tablet, of old gold, on the south alone.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "taiwan")
        // OpenStreetMap's middle of the gate (way 246651384).
        XCTAssertEqual(Self.landmark.latitude, 25.0369095, accuracy: 0.000_000_1)
        XCTAssertEqual(Self.landmark.longitude, 121.5080853, accuracy: 0.000_000_1)
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, full ? 3_498 : 1_398)
            func expect(_ points: [Map3DVertex], _ expected: [Float], _ name: String) throws {
                let xs = points.map(\.x), ys = points.map(\.y)
                for (found, wanted) in zip(try [XCTUnwrap(xs.min()), XCTUnwrap(xs.max()), XCTUnwrap(ys.min()), XCTUnwrap(ys.max())], expected) {
                    XCTAssertEqual(found, wanted, accuracy: 0.02, "\(name) \(full)")
                }
            }
            try expect(model.vertices, [-10.37, 10.37, -10.37, 10.37], "its box")
            try expect(model.vertices.filter { $0.color == Map3DPalette.park }, [-10.03, 10.03, -10.03, 10.03], "the lawn")
            // Two dragons' tails stand highest, over the ends of the ridge.
            XCTAssertEqual(model.vertices.map(Self.up).max() ?? 0, 14.22, accuracy: 0.02)
            try expect(model.vertices.filter { Self.up($0) > 14.18 }, full ? [-1.95, 1.95, -1.03, 1.03] : [-1.98, 1.98, -1.04, 1.04], "the ridge's ends")
            // The battlements' height holds gold on the tablet alone: it
            // faces 24.8 degrees west of south.
            let tablet = model.vertices.filter { $0.color == Map3DPalette.slatGold && (5.2...6.4).contains(Self.up($0)) }
            XCTAssertFalse(tablet.isEmpty)
            for corner in tablet {
                let turn = Float(24.8 * Double.pi / 180)
                XCTAssertGreaterThan(-corner.x * sin(turn) - corner.y * cos(turn), 4, "gold on another side")
            }
            // A single roof of green glazed tile with ridges of old gold; none
            // of the roof of gold tile it takes the place of.
            let colours = Set(model.vertices.map(\.color))
            XCTAssertTrue(colours.isSuperset(of: [Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.ground]))
            XCTAssertFalse(colours.contains(Map3DTaipeiLandmark.palette["goldTile"]!))
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "nothing of it is glass")
        }
    }

    /// The gate built in code (decision 457) is gone, so the two never stand
    /// in one another: only one landmark stands on the roundabout.
    func testNoOtherLandmarkStandsThere() throws {
        func away(_ latitude: Double, _ longitude: Double) -> Double {
            hypot((latitude - Self.landmark.latitude) * 110_774, (longitude - Self.landmark.longitude) * 100_870)
        }
        XCTAssertFalse(Map3DTaipeiLandmark.allCases.contains { "\($0)" == "smallSouthGate" })
        XCTAssertGreaterThan(try XCTUnwrap(Map3DTaipeiLandmark.allCases.map { away($0.latitude, $0.longitude) }.min()), 200)
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { away($0.latitude, $0.longitude) < 200 }.map(\.id), [Self.landmark.id])
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under it in each
    /// game: at every one of 16 beginnings, as the map draws it, levelled
    /// (decision 737), the foot of its island goes on down into it, and the
    /// pavements of the streets round it, which reach across the island's
    /// edge (`testOnTheMap`) and lie higher than anything else the map lays
    /// there, cover none of its kerb, lawn or paving.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let near = Self.landmark.model(full: true), models = [near, Self.landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { Self.up($0) < -1.75 } }
        XCTAssertGreaterThan(feet.count, 200)
        let island = models.flatMap { Self.spots(of: $0) { (0.19...0.36).contains(Self.up($0)) } }
        XCTAssertGreaterThan(island.count, 1_000)
        XCTAssertGreaterThan(Map3DScene.Builder.sidewalkLift, Map3DScene.Builder.lift(of: .wood))
        var least = Float.infinity, over = -Float.infinity
        for step in 0..<16 {
            var (builder, centre) = try Self.scene(Self.landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
            let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: Self.landmark.sink, deck: nil,
                                                  registration: Self.landmark)
            XCTAssertNil(footing.plinth)
            for foot in feet {
                least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z)
            }
            for spot in island {
                over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) + Map3DScene.Builder.sidewalkLift - footing.ground - spot.z)
            }
        }
        print("DECISION-2033: its feet at least \(least) m in the ground, a pavement at most \(over) m over its island")
        XCTAssertGreaterThan(least, 1, "in the air")
        XCTAssertLessThan(over, -0.04, "a pavement over its island")
    }

    /// The base map has the roundabout as a wood, where the map plants
    /// trees at spots that move with where the game began, and the pavement
    /// of a street reaches across the island's edge with its trees and
    /// lamps: at three beginnings one of them would stand on the island; none
    /// does, and those round it stay.
    func testNoTreeOrLampOfTheMapsStandsOnIt() throws {
        let tiles = try Self.tiles.get()
        for (east, north) in [(0.0, 0.0), (48, 32), (56, 8)] {
            let (latitude, longitude) = Self.beginning(east: east, north: north)
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: latitude, longitude: longitude, half: 100)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
            _ = builder.addBaseMap(Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY))
            builder.addConifers(clearOf: [])
            let place = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
            let centre = builder.point(x: place.x, y: place.y, height: 0)
            let before = Self.distances(builder.props.values.joined(), from: centre)
            builder.removePropsOnLandmarks()
            let after = Self.distances(builder.props.values.joined(), from: centre)
            XCTAssertLessThan(before.min() ?? .infinity, 10.37, "nothing to keep off, \(east) \(north)")
            XCTAssertGreaterThan(after.min() ?? 0, 10.37, "on it, \(east) \(north)")
            // Its plan is in squares of 4 m, so a little beyond it too.
            XCTAssertEqual(after.filter { $0 > 15 }, before.filter { $0 > 15 }, "round it, \(east) \(north)")
        }
    }

    /// The same in a scene as the game builds it, of the 200 m round it.
    func testNoneStandsOnItInAWholeScene() throws {
        let (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: Self.landmark.latitude,
                                                                          longitude: Self.landmark.longitude, half: 100)
        let place = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                               baseMap: try Self.tiles.get(), cityTiles: [], heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                               lineBands: nil, railways: nil, temples: nil)
        let found = Self.distances(scene.chunks.flatMap(\.props), from: builder.point(x: place.x, y: place.y, height: 0))
        XCTAssertGreaterThan(found.min() ?? 0, 10.37)
        XCTAssertGreaterThan(found.filter { $0 < 60 }.count, 5, "the streets round it")
    }

    private static let tiles = Result {
        try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                    options: .alwaysMapped))
    }

    /// How far each of `props` stands from `centre`, nearest first.
    private static func distances(_ props: some Sequence<Map3DInstance>, from centre: Map3DPoint) -> [Float] {
        props.map { hypot($0.transform[12] - centre.x, $0.transform[14] - centre.z) }.sorted()
    }

    /// Where a game begun `east` and `north` metres from the gate begins.
    private static func beginning(east: Double, north: Double) -> (latitude: Double, longitude: Double) {
        let degree = 111_319.49
        return (landmark.latitude + north / degree, landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180)))
    }

    /// Nothing the game still draws under anything of it: its own outline
    /// (way 246651384) not drawn again, every building round the roundabout
    /// kept, no street through it.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try Self.tiles.get()
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let landmark = Self.landmark, id = landmark.id
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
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
        XCTAssertGreaterThan(clear, 0, "on a street")
        XCTAssertGreaterThan(streets, 5, "the streets round it")
        // The map's own wood of the roundabout, under its lawn.
        let covers = Set(map.areas.filter { area in
            area.rings.first.map { ring in points.contains { Self.inside($0.x, $0.y, ring.map { Map3DPoint(Float($0.x), 0, Float($0.z)) }) } } ?? false
        }.map(\.cover))
        XCTAssertEqual(covers, [.wood])

        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [Map3DPoint] = [], stays = 0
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
            stays += 1
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2033: the nearest street's edge \(clear) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays) drawn within 250 m")
        XCTAssertEqual(gone.count, 1, "its own outline, no other")
        XCTAssertLessThan(gone.map { hypot($0.x, $0.z) }.max() ?? .infinity, 5)
        XCTAssertGreaterThanOrEqual(stays, 5, "the buildings round it")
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
        let (latitude, longitude) = beginning(east: east, north: north)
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
