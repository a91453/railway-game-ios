import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1943: Zhishanyan's Huiji Temple, Lugang Longshan Temple, the
/// Eternal Golden Castle and the Former British Consular Residence at Takow,
/// the studio's models: as they were passed, over the very ground they were
/// surveyed on, their walls down into the ground and their courts clear of
/// it wherever the game began, no street through them, the real buildings
/// they are made from not drawn again in them and their neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DEternalGoldenCastleTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its near model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its westernmost highest point, metres east and north of that
        /// origin and over its floor.
        let tip: (east: Float, north: Float, up: Float)
        /// How far the far model's box and highest point may be from them.
        let reach: Float
        /// Its floor over the lowest foot of its model.
        let floor: Float
        /// What it is paved with, and between what heights over its floor.
        let paving: UInt32, paved: ClosedRange<Float>
        /// How near its walls a street's middle comes.
        let street: Float
        /// The outlines of OpenStreetMap's it stands in the place of.
        let gone: Int
        let glass: Set<UInt32>
    }

    private static let huiji = Model(
        landmark: Map3DHuijiTemple.registration, latitude: 25.1030869, longitude: 121.5307957, near: 3_396, far: 1_446,
        west: -24.01, east: 23.91, south: -23.89, north: 31.11, tip: (5.13, 17.04, 13.20), reach: 0.01, floor: 6.5,
        paving: Map3DPalette.taipeiTemplePavingWarm, paved: 0...1, street: 10, gone: 1, glass: [])
    private static let lugang = Model(
        landmark: Map3DLugangLongshanTemple.registration, latitude: 24.050474599, longitude: 120.435588251, near: 5_574, far: 2_026,
        west: -69.14, east: 67.85, south: -28.94, north: 29.71, tip: (5.24, 7.34, 12.65), reach: 0.13, floor: 0.25,
        paving: Map3DPalette.limestoneWarm, paved: 0...0.2, street: 1, gone: 10, glass: [])
    /// The far model's flagpole is 0.15 m taller and 0.7 m away.
    private static let castle = Model(
        landmark: Map3DEternalGoldenCastle.registration, latitude: 22.98757, longitude: 120.15885, near: 5_560, far: 1_924,
        west: -127.26, east: 130.14, south: -126.82, north: 130.14, tip: (35.31, 29.70, 7.48), reach: 0.7, floor: 1,
        paving: Map3DPalette.plaza, paved: 0...1, street: 4, gone: 1, glass: [])
    private static let consulate = Model(
        landmark: Map3DBritishConsulateTakow.registration, latitude: 22.6188498, longitude: 120.2668902, near: 5_480, far: 1_818,
        west: -13.68, east: 13.69, south: -17.95, north: 17.96, tip: (-3.87, -0.64, 10.20), reach: 0.01, floor: 3.5,
        paving: Map3DPalette.hallWalls[3], paved: 1...3, street: 10, gone: 2, glass: [Map3DPalette.slateRoofTile])
    private static let all = [huiji, lugang, castle, consulate]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it: its box, and its highest point (a ridge's end,
    /// the castle's flagpole, the residence's chimney). Three registrations
    /// are off the studio's origin, at the middle of their footprint; the
    /// models stand where they would at that origin.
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
                let model = landmark.model(full: full), name = "\(id) \(full)", within = full ? 0.011 : max(0.011, item.reach)
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: within, name)
                let top = try XCTUnwrap(model.vertices.map(\.z).max())
                let tip = try XCTUnwrap(model.vertices.filter { $0.z > top - 0.005 }.min { $0.x < $1.x })
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: within, name)
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: within, name)
                XCTAssertEqual(top - item.floor, item.tip.up, accuracy: min(within, 0.16), name)
            }
        }
    }

    /// The residence's windows are glass, all upright, lit after dark;
    /// nothing of the temples and the castle is.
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
    /// game: at every one of 16 beginnings every foot goes on down into it,
    /// and it is under all they are paved with: the temples' courts, the
    /// castle's drill ground and the residence's main floor.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let metresPerDegree = 111_319.49
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            let models = [near, landmark.model(full: false)]
            // The paving, a point every metre or so of it.
            var clear: [Map3DVertex] = []
            for at in stride(from: 0, to: near.indices.count - 2, by: 3) {
                let a = near.vertices[Int(near.indices[at])], b = near.vertices[Int(near.indices[at + 1])], c = near.vertices[Int(near.indices[at + 2])]
                guard a.color == item.paving, a.nz > 0.9, item.paved.contains(a.z - item.floor) else { continue }
                let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)).rounded(.up)))
                for i in 0...steps {
                    for j in 0...(steps - i) {
                        let u = Float(i) / Float(steps), v = Float(j) / Float(steps)
                        var spot = a
                        spot.x += (b.x - a.x) * u + (c.x - a.x) * v
                        spot.y += (b.y - a.y) * u + (c.y - a.y) * v
                        clear.append(spot)
                    }
                }
            }
            XCTAssertGreaterThan(clear.count, 300, id)
            var least = Float.infinity, over = -Float.infinity
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(
                    map: "taiwan", latitude: landmark.latitude + north / metresPerDegree,
                    longitude: landmark.longitude + east / (metresPerDegree * cos(landmark.latitude * .pi / 180)), half: 300)
                let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                let centre = builder.point(x: place.x, y: place.y, height: 0)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                XCTAssertNil(footing.plinth, id)
                for model in models {
                    let feet = model.vertices.filter { $0.z < 0.05 }
                    XCTAssertGreaterThan(feet.count, 5, id)
                    for foot in feet {
                        least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z)
                    }
                }
                for spot in clear {
                    over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) - footing.ground - spot.z)
                }
            }
            print("DECISION-1943 \(id): its feet at least \(least) m in the ground, the ground at most \(over) m over its paving")
            XCTAssertGreaterThan(least, 0.15, "\(id): in the air")
            XCTAssertLessThan(over, 0, "\(id): the ground over its paving")
        }
    }

    /// No building the game still draws under anything of theirs, their own
    /// outlines not drawn again and nothing else taken from beside them, and
    /// no street through them. Two alleys run along Lugang Longshan Temple's
    /// walls: drawn 3.5 m wide, wider than they are, their near edge goes up
    /// to 0.7 m under the wall's foot. No traffic drives on a service road.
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
                nearest = min(nearest, least)
                if road.kind != .service { XCTAssertGreaterThan(least, half, "\(id): on a \(road.kind) road") }
            }
            XCTAssertGreaterThan(nearest, item.street, "\(id): on a street")
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")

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
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1943 \(id): a street's middle \(nearest) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 250 m")
            XCTAssertEqual(gone.count, item.gone, "\(id): its own outlines and no other")
            XCTAssertGreaterThan(stays.count, 3, id)
            for spot in landmark.keeps {
                XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "\(id): the building at \(spot)")
            }
        }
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
