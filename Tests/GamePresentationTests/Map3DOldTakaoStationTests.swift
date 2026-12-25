import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2042: the old Takao Station in Hamasen, Kaohsiung, the studio's
/// model of the station house and the 70 m platform beside it: as it was
/// passed, over the very ground it was surveyed on, every wall down in the
/// ground and the ground over none of its paving wherever the game began,
/// the outlines it is made from not drawn again in it and its neighbours
/// kept, no street through it, and standing beside the light rail once that
/// is bought. (`Map3DLandmarkRegistryTests` holds its hashes, size and
/// budgets.)
final class Map3DOldTakaoStationTests: XCTestCase {
    private static let landmark = Map3DOldTakaoStation.registration
    /// The studio's origin, the middle of the station house, from which it
    /// measured everything.
    private static let latitude = 22.6217311, longitude = 120.2755615
    /// Its front ground over the lowest foot of its model.
    private static let front: Float = 3

    /// Every triangle kept, and the model within a centimetre or two of
    /// where the studio measured it: its box, its highest point (a ridge
    /// end's tile), the porch on the west and the platform's posts on the
    /// east. It is registered at the middle of its footprint, 15.3 m from
    /// the studio's origin, and stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "taiwan")
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: Self.latitude, longitudeDegrees: Self.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: Self.latitude, longitude: Self.longitude)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let east = Float((middle.x - origin.x) / metre), north = Float(-(middle.y - origin.y) / metre)
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, full ? 4_198 : 1_700)
            func expect(_ points: [Map3DVertex], _ expected: [Float], _ name: String) throws {
                let xs = points.map { $0.x + east }, ys = points.map { $0.y + north }
                let found = try [XCTUnwrap(xs.min()), XCTUnwrap(xs.max()), XCTUnwrap(ys.min()), XCTUnwrap(ys.max())]
                for (found, wanted) in zip(found, expected) { XCTAssertEqual(found, wanted, accuracy: 0.02, "\(name) \(full)") }
            }
            try expect(model.vertices, [-10.57, 34.57, -24.99, 43.92], "its box")
            try expect(model.vertices.filter { $0.color == Map3DPalette.timber }, [-9.35, -3.33, -1.82, 4.58], "the porch's boards")
            let posts = model.vertices.filter { $0.color == Map3DPalette.patinaGreen }
            XCTAssertGreaterThan(try XCTUnwrap(posts.map { $0.x + east }.min()), 0, "the platform is east of the house")
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).min()), 0, accuracy: 0.011)
            let tip = try XCTUnwrap(model.vertices.map(\.z).max())
            XCTAssertEqual(tip - Self.front, 7.34, accuracy: 0.011)
        }
    }

    /// Its windows and doors are glass, upright, lit after dark; its porch's
    /// sloping roof and its tiles, in the same colours, are not.
    func testOnlyTheWindowsAreGlass() {
        for full in [true, false] {
            let model = Self.landmark.model(full: full), panes = model.vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.01 && $0.color == Map3DPalette.slateRoofTile })
            XCTAssertTrue(panes.allSatisfy { $0.z < Self.front + 3.3 }, "the roof's tiles")
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under it in each
    /// game: at every one of 16 beginnings, as the map draws it, levelled
    /// (decision 737), the foot of every wall goes on down into it, and
    /// neither it nor anything laid on it covers the paving before the
    /// porch, the porch's boards, the platform or the paving beside it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        var least = Float.infinity, over = -Float.infinity
        for step in 0..<16 {
            var (builder, centre) = try Self.scene(Self.landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let stands = try Self.standing(in: &builder, at: centre)
            least = min(least, stands.least)
            over = max(over, stands.over)
        }
        print("DECISION-2042 its feet at least \(least) m in the ground, the ground at most \(over) m over its paving")
        XCTAssertGreaterThan(least, 2, "in the air")
        XCTAssertLessThan(over, -0.05, "the ground over its paving")
    }

    /// How far the lowest of its feet is in the ground `builder` draws round
    /// `centre`, and how far that ground, a park on it, comes over any of its
    /// paving (less than nothing: under it).
    private static func standing(in builder: inout Map3DScene.Builder, at centre: Map3DPoint) throws -> (least: Float, over: Float) {
        let near = landmark.model(full: true), models = [near, landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        XCTAssertGreaterThan(feet.count, 50)
        let paving = models.flatMap { spots(of: $0) { (0.19...0.96).contains($0.z - front) } }
        XCTAssertGreaterThan(paving.count, 1_000)
        let body = try XCTUnwrap(landmark.body).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
        XCTAssertNil(footing.plinth)
        func ground(_ v: Map3DVertex) -> Float { builder.drawnGround(x: centre.x + v.x, z: centre.z - v.y) - footing.ground - v.z }
        return try (XCTUnwrap(feet.map(ground).min()), XCTUnwrap(paving.map(ground).max()) + Map3DScene.Builder.lift(of: .park))
    }

    /// No street through it; of the map's own buildings only the two it is
    /// made from are not drawn, the station house and the platform's canopy
    /// (a block 70 m long otherwise), and its neighbours are: the metro
    /// station's entrance beside it, the light rail stop's two shelters and
    /// the house north of the platform.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let landmark = Self.landmark, near = landmark.model(full: true)
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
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
        XCTAssertGreaterThan(streets, 5, "the streets round it")
        XCTAssertGreaterThan(clear, 0, "on a street")

        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = [], nearest = Float.infinity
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
            nearest = min(nearest, points.map { Self.edge($0, ring) }.min() ?? 0)
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2042 the nearest street's edge \(clear) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 250 m, the nearest \(nearest) m away")
        XCTAssertEqual(gone.count, 2, "its own two outlines, no other")
        for (x, y) in [(Float(-11.9), Float(-9.5)), (4.8, -0.1)] {
            XCTAssertTrue(gone.contains { hypot($0.x - x, -$0.z - y) < 1 }, "its outline at \(x), \(y)")
        }
        // Ways 303165537, 1056803932, 1247688196 and 618142472.
        for (x, y) in [(Float(-31.3), Float(-31.7)), (8.1, -31.5), (25.8, -13.5), (25.4, 55.0)] {
            XCTAssertTrue(stays.contains { Self.inside(x, y, $0) }, "the neighbour at \(x), \(y)")
        }
        XCTAssertGreaterThan(stays.count, 20, "the buildings round it")
    }

    /// The Circular Light Rail bought: its tracks and Hamasen's platforms
    /// are laid along the east of the old platform, clear of it, and the
    /// station stands, its feet in the ground and its paving clear of it
    /// there too. (The box round it east and north reaches over them:
    /// without `body` it would go.)
    @MainActor
    func testItStandsBesideTheBoughtLightRail() throws {
        let landmark = Self.landmark
        let session = try RealLineAcquisitionTests.game(round: "krtc:C", side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:C" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let world = session.world
        var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(built.contains(landmark.id), "\(built.sorted())")
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0), near = landmark.model(full: true)
        var track = Float.infinity
        for line in builder.state.track.trackLines where line.kind != .tunnel {
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                track = min(track, Self.distance(SIMD2(a.x - centre.x, centre.z - a.z), SIMD2(b.x - centre.x, centre.z - b.z), to: near))
            }
        }
        print("DECISION-2042 the bought light rail's nearest track \(track) m away")
        XCTAssertGreaterThan(track, 4, "the trams' room")
        XCTAssertLessThan(track, 20, "the light rail beside it")
        let box = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
        XCTAssertFalse(builder.isClearOfTrack(box), "the measure: the box round it reaches over the tracks")
        // Its ground there is the world's own, not levelled, by the track.
        builder.levelGround(under: world.railwaySnapshot())
        let stands = try Self.standing(in: &builder, at: centre)
        print("DECISION-2042 beside the light rail its feet \(stands.least) m in the ground, the ground \(stands.over) m over its paving")
        XCTAssertGreaterThan(stands.least, 2, "in the air")
        XCTAssertLessThan(stands.over, -0.05, "the ground over its paving")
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

    /// How far a place is from the outline `ring`.
    private static func edge(_ point: SIMD2<Float>, _ ring: [Map3DPoint]) -> Float {
        zip(ring, ring.dropFirst() + ring.prefix(1)).map { Map3DScene.Builder.distance(Map3DPoint(point.x, 0, -point.y), $0, $1) }.min() ?? 0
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