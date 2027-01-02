import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2004: the former Taichung Prefectural Hall, the studio's model:
/// as it was passed, over the very ground it was surveyed on, its entrance to
/// the east, every wall down into the ground and the ground over none of its
/// court wherever the game began, no street through it, the four real
/// buildings it is made from not drawn again in it, and its neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budget.)
final class Map3DTaichungPrefecturalHallTests: XCTestCase {
    private static let landmark = Map3DTaichungPrefecturalHall.registration
    /// The studio's origin, on the entrance's axis, from which it measured
    /// everything.
    private static let latitude = 24.1385523, longitude = 120.6783099
    /// The street at the foot of its walls over the lowest foot of its model,
    /// at its middle.
    private static let street: Float = 1.52
    /// How far its street, court and floors rise a metre north.
    private static let slope: Float = 0.0123

    /// How high a point of its model is over the studio's street.
    private static func up(_ point: Map3DVertex) -> Float { point.z - street - slope * point.y }

    /// Every triangle kept, and the model within a centimetre or two of
    /// where the studio measured it, but for its lean: its box, its highest
    /// point (the middle flagpole, over the entrance on the east), the court's
    /// lawn and the timber house on the south. It is registered at the middle
    /// of its footprint, 30.5 m from the studio's origin, and stands where it
    /// would at that origin.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "taiwan")
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: Self.latitude, longitudeDegrees: Self.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: Self.latitude, longitude: Self.longitude)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let east = Float((middle.x - origin.x) / metre), north = Float(-(middle.y - origin.y) / metre)
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, full ? 4_500 : 1_800)
            func box(_ points: [Map3DVertex]) throws -> [Float] {
                let xs = points.map { $0.x + east }, ys = points.map { $0.y + north }
                return try [XCTUnwrap(xs.min()), XCTUnwrap(xs.max()), XCTUnwrap(ys.min()), XCTUnwrap(ys.max())]
            }
            func expect(_ points: [Map3DVertex], _ expected: [Float], _ name: String) throws {
                for (found, wanted) in zip(try box(points), expected) { XCTAssertEqual(found, wanted, accuracy: 0.02, "\(name) \(full)") }
            }
            try expect(model.vertices, [-82.85, 26.99, -75.13, 50.61], "its box")
            try expect(model.vertices.filter { $0.color == Map3DPalette.park }, [-49.18, -4.97, -23.51, 28.68], "the lawn")
            try expect(model.vertices.filter { $0.color == Map3DPalette.timber }, [-49.83, -30.65, -74.57, -55.57], "the timber house")
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(Self.up).min()), -0.75, accuracy: 0.02)
            let tip = try XCTUnwrap(model.vertices.max { $0.z < $1.z })
            XCTAssertEqual(tip.x + east, 20.37, accuracy: 0.02)
            XCTAssertEqual(tip.y + north, 0.62, accuracy: 0.02)
            XCTAssertEqual(Self.up(tip), 23.22, accuracy: 0.02)
        }
    }

    /// Its windows and doors are glass, all upright (to the centimetre the
    /// model is kept in), lit after dark; nothing
    /// else of it is.
    func testOnlyTheWindowsAreGlass() {
        for full in [true, false] {
            let model = Self.landmark.model(full: full), panes = model.vertices.filter { $0.isWindow }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.05 && $0.color == Map3DPalette.signBracket })
            XCTAssertEqual(panes.count, model.vertices.filter { $0.color == Map3DPalette.signBracket }.count)
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under it in each
    /// game: at every one of 16 beginnings, as the map draws it, levelled
    /// (decision 737), the foot of every wall goes on down into it, and
    /// neither it nor anything laid on it covers the court's paving or lawn.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let near = Self.landmark.model(full: true), models = [near, Self.landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { Self.up($0) < -0.73 } }
        XCTAssertGreaterThan(feet.count, 400)
        let court = models.flatMap { Self.spots(of: $0) { (0.07...0.23).contains(Self.up($0)) } }
        XCTAssertGreaterThan(court.count, 5_000)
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
            for spot in court {
                over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) + Map3DScene.Builder.lift(of: .park) - footing.ground - spot.z)
            }
        }
        print("DECISION-2004: its feet at least \(least) m in the ground, the ground at most \(over) m over its court")
        XCTAssertGreaterThan(least, 0.1, "in the air")
        XCTAssertLessThan(over, -0.01, "the ground over its court")
    }

    /// No building the game still draws under anything of it, no street
    /// through it, and its nearest neighbours kept. The map's outlines are
    /// older than its restoration: 14 are not drawn, eight of them the hall,
    /// its porch and the buildings on its site, and six the annexes beside
    /// them (some 940 m² in all) that OpenStreetMap no longer has.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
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
        // What the map lays under it is no higher than a park.
        let covers = Set(map.areas.filter { area in area.rings.first.map { ring in points.contains { Self.inside($0.x, $0.y, ring.map { Map3DPoint(Float($0.x), 0, Float($0.z)) }) } } ?? false }.map(\.cover))
        XCTAssertFalse(covers.contains(.water), "water under it")

        builder.target = .near
        let placed = Self.triangles(builder)
        let beside = Map3DTaichungDatunDistrictOffice.registration
        let at = frame.worldPosition(ofLandmark: beside.id, latitude: beside.latitude, longitude: beside.longitude)
        let office = builder.point(x: at.x, y: at.y, height: 0)
        var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = [], offices = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            // The City Office across the corner is a landmark of its own
            // since decision 2604: its old building is none of this one's.
            guard hypot(middle.x - 101.65, middle.z - 17.26) > 6 else { continue }
            // Drawn by the scene itself, one at a time.
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                // Decision 2589: the Datun District Office's own four, west of it.
                if abs(middle.x - office.x) < beside.size.x / 2, abs(middle.z - office.z) < beside.size.y / 2 {
                    offices += 1
                    continue
                }
                gone.append(middle)
                continue
            }
            stays.append(ring)
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2004: the nearest street's edge \(clear) m away, on \(covers); not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 250 m")
        XCTAssertEqual(offices, 4, "the Datun District Office's own")
        XCTAssertEqual(gone.count, 14, "its own outlines and the old annexes among them, no other")
        // The police building and the cultural heritage office on the west,
        // and the block on the south (ways 1240365916, 1240365917 and
        // 1312138411).
        for (x, y) in [(Float(-90), Float(22)), (-88, -3), (-27, -74)] {
            XCTAssertTrue(stays.contains { Self.inside(x, y, $0) }, "the neighbour at \(x), \(y)")
        }
        XCTAssertGreaterThanOrEqual(stays.count, 250, "the buildings round it")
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
