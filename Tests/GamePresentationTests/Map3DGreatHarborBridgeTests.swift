import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2002: Kaohsiung's Great Harbor Bridge, the studio's model in the
/// place of decision 592's: as it was passed, over the very water it was
/// surveyed on, its piers' feet under the water and its ends in the quays
/// wherever the game began, the warehouses at its foot drawn still, no
/// street through it, and standing beside the light rail once that is
/// bought. (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DGreatHarborBridgeTests: XCTestCase {
    private static let landmark = Map3DGreatHarborBridge.registration
    /// How high its model's quay level is over its lowest foot.
    private static let quay: Float = 4
    /// Where it turns, metres east and north of its middle: 22.6177652,
    /// 120.2838191, as surveyed.
    private static let axis = SIMD2<Float>(-13.58, -14.85)
    /// How far a point of it is along the bridge, towards the light rail.
    private static func along(_ v: Map3DVertex) -> Float {
        let way = Float(63.0122) * .pi / 180
        return v.x * cos(way) + v.y * sin(way)
    }

    /// Every triangle kept, near and far; its box round the studio's origin,
    /// its mast's tip over the pier it turns on, and nothing of it glass.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        XCTAssertEqual(landmark.latitude, 22.6178995)
        XCTAssertEqual(landmark.longitude, 120.2839513)
        for full in [true, false] {
            let model = landmark.model(full: full), name = full ? "near" : "far"
            XCTAssertEqual(model.indices.count / 3, full ? 4_486 : 1_768, name)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, name)
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y)
            XCTAssertEqual(try XCTUnwrap(xs.min()), -39.04, accuracy: 0.011, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()), full ? 39.04 : 38.95, accuracy: 0.011, name)
            XCTAssertEqual(try XCTUnwrap(ys.min()), -63.52, accuracy: 0.011, name)
            XCTAssertEqual(try XCTUnwrap(ys.max()), full ? 63.52 : 63.49, accuracy: 0.011, name)
            let tip = try XCTUnwrap(model.vertices.max { $0.z < $1.z })
            XCTAssertEqual(tip.z - Self.quay, 56.30, accuracy: 0.011, name)
            XCTAssertEqual(tip.x, Self.axis.x, accuracy: 0.1, name)
            XCTAssertEqual(tip.y, Self.axis.y, accuracy: 0.1, name)
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began: at every one of 16 beginnings the water at the
    /// bridge's middle is the quay's level, every pier goes down under it
    /// and the turning pier's top shows over it; the feet of its stairs,
    /// ramps and abutment are in the quays, which rise at most a metre and
    /// a half over the lowest step.
    func testItStandsInTheWaterAndOnTheQuaysWhereverTheGameBegan() throws {
        let landmark = Self.landmark, near = landmark.model(full: true)
        let models = [near, landmark.model(full: false)]
        let piers = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        // What stands on the quays: the stairs and ramps at one end, the
        // ramp at the other.
        let ends = models.flatMap { model in
            model.vertices.filter { $0.z > 3.3 && $0.z < 3.8 && (Self.along($0) > 50 || Self.along($0) < -61) }
        }
        XCTAssertGreaterThan(piers.count, 20)
        XCTAssertGreaterThan(ends.count, 20)
        var pierLeast = Float.infinity, endLeast = Float.infinity, endMost = -Float.infinity
        for step in 0..<16 {
            var (builder, centre) = try Self.scene(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let body = try XCTUnwrap(landmark.body).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
            let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
            XCTAssertNil(footing.plinth)
            func over(_ foot: Map3DVertex) -> Float { builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z }
            pierLeast = min(pierLeast, piers.map(over).min() ?? 0)
            endLeast = min(endLeast, ends.map(over).min() ?? 0)
            endMost = max(endMost, ends.map(over).max() ?? 0)
            // The turning pier's cap is 0.25 m over the quay's level.
            XCTAssertLessThan(builder.drawnGround(x: centre.x + Self.axis.x, z: centre.z - Self.axis.y), footing.ground + Self.quay + 0.2, "beginning \(step)")
        }
        print("DECISION-2002 its piers at least \(pierLeast) m under the water, its ends \(endLeast) to \(endMost) m in the quays")
        XCTAssertGreaterThan(pierLeast, 3.9, "a pier's foot shows")
        XCTAssertGreaterThan(endLeast, 0.2, "an end in the air")
        XCTAssertLessThan(endMost, 1.9, "its stairs under the quay")
    }

    /// No street through it; nothing the map draws under it but what it
    /// stands in the place of, and the warehouses either side of its south
    /// end, one of them 0.8 m from it, drawn still.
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
        var gone: [Map3DPoint] = [], stays = 0, nearest = Float.infinity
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
            nearest = min(nearest, points.map { Self.edge($0, ring) }.min() ?? 0)
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2002 the nearest street's edge \(clear) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays) drawn within 250 m, the nearest \(nearest) m away")
        XCTAssertEqual(gone.count, 0, "a neighbour gone")
        XCTAssertGreaterThan(stays, 20, "the buildings round it")
    }

    /// The Circular Light Rail bought: its tracks and Dayi Pier-2's
    /// platforms are laid past the foot of the stairs, clear of the bridge,
    /// and it stands. (The box round it east and north reaches over them:
    /// without `body` it would go.)
    @MainActor
    func testItStandsBesideTheBoughtLightRail() throws {
        let landmark = Self.landmark
        let session = try RealLineAcquisitionTests.game(round: "krtc:C", side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:C" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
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
        print("DECISION-2002 the bought light rail's nearest track \(track) m away")
        XCTAssertGreaterThan(track, 4, "the trams' room")
        XCTAssertLessThan(track, 20, "the light rail past its stairs")
        let box = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
        XCTAssertFalse(builder.isClearOfTrack(box), "the measure: the box round it reaches over the tracks")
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