import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1965: Rovaniemi's five landmarks, the studio's models: Arktikum
/// (in place of the glass tube that lay across Kantatie 79), the Aalto
/// Center, Pilke, Korundi and Ounasvaara's ski jumps: as they were passed,
/// over the very ground they were surveyed on, their feet down into the
/// ground the map draws and their floors clear of it, no street under them,
/// the real buildings they are made from not drawn again in them and their
/// neighbours kept. (`Map3DLandmarkRegistryTests` holds their hashes, sizes
/// and budgets.)
final class Map3DRovaniemiLandmarksTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its near model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its highest point, metres east and north of that origin and over
        /// its floor.
        let tip: (east: Float, north: Float, up: Float)
        /// How far the far model's box and height may be from them.
        let reach: Float
        /// Its floor over the lowest foot of its model, at its middle, and
        /// how far that rises a metre east and north.
        let floor: Float
        let slope: (east: Float, north: Float)
        /// The level faces the ground must stay under, metres over its
        /// floor: thresholds and paving, Pilke's street floor and terrace,
        /// all that lies over the ski jumps' supports.
        let deck: ClosedRange<Float>
        let glass: Set<UInt32>
        /// OpenStreetMap's outlines it stands in the place of.
        let gone: Int

        /// What the slope adds `x` metres east and `y` north of its middle.
        func lean(_ x: Float, _ y: Float) -> Float { slope.east * x + slope.north * y }
    }

    private static let arktikum = Model(
        landmark: Map3DRovaniemiArcticGallery.registration, latitude: 66.507444, longitude: 25.725775, near: 5_566, far: 2_186,
        west: -22.99, east: 115.68, south: -21.38, north: 159.22, tip: (-8.41, 19.31, 15.00), reach: 0.16, floor: 4.19,
        slope: (-0.0119, -0.0278), deck: 0...0.6, glass: [Map3DPalette.paneSky, Map3DPalette.bridge], gone: 2)
    private static let aalto = Model(
        landmark: Map3DRovaniemiAaltoCenter.registration, latitude: 66.4967, longitude: 25.7224, near: 5_534, far: 1_750,
        west: -128.39, east: 167.57, south: -78.85, north: 82.42, tip: (-73.60, 64.96, 18.97), reach: 0.01, floor: 2.49,
        slope: (-0.0005, 0.0177), deck: 0...0.6, glass: [Map3DPalette.paneSky], gone: 3)
    private static let pilke = Model(
        landmark: Map3DRovaniemiPilke.registration, latitude: 66.507450, longitude: 25.725135, near: 4_722, far: 2_148,
        west: -49.70, east: 9.83, south: -32.26, north: 48.83, tip: (-33.48, 28.51, 27.62), reach: 0.01, floor: 0.25,
        slope: (0, 0), deck: 9.85...10.05, glass: [Map3DPalette.paneSky], gone: 1)
    private static let korundi = Model(
        landmark: Map3DRovaniemiKorundi.registration, latitude: 66.5009250, longitude: 25.7185411, near: 5_364, far: 2_172,
        west: -38.00, east: 38.94, south: -51.80, north: 70.22, tip: (-8.37, -40.18, 14.10), reach: 0.01, floor: 1.16,
        slope: (-0.0143, 0.0109), deck: 0...0.6, glass: [Map3DPalette.paneSky], gone: 1)
    /// The far model leaves the judges' tower's balcony 0.08 m short.
    private static let skiJump = Model(
        landmark: Map3DRovaniemiOunasvaaraSkiJump.registration, latitude: 66.506246, longitude: 25.780918, near: 5_288, far: 1_212,
        west: -6.08, east: 27.97, south: -128.76, north: 0.86, tip: (3.84, -127.39, 67.85), reach: 0.09, floor: 0.25,
        slope: (0, 0), deck: 12...70, glass: [Map3DPalette.paneSky], gone: 3)
    private static let all = [arktikum, aalto, pilke, korundi, skiJump]

    /// The scene round a landmark, its ground as the map draws it (levelled,
    /// decision 737, and let down to its water), and its middle there. The
    /// map's games all begin at one place, so its ground is one.
    private static func scene(_ item: Model, half: Double = 400) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame, centre: Map3DPoint) {
        let landmark = item.landmark
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "rovaniemi", latitude: landmark.latitude, longitude: landmark.longitude, half: half)
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        builder.state.water.grid = ground.water
        builder.levelGround(under: GameWorld.newOverseasGame(ground).railwaySnapshot())
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (builder, frame, builder.point(x: place.x, y: place.y, height: 0))
    }

    /// Every triangle kept, and each model within 2 cm of where the studio
    /// measured it: its box, and its highest point. The registrations are
    /// at the middle of their footprints; the models stand where they would
    /// at the studio's origins (Arktikum's forecourt at 66.507444,
    /// 25.725775, not on Kantatie 79 as before).
    func testTheyStandAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "rovaniemi")
            let origin = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
            let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let shift = (east: Float((middle.x - origin.x) / metre), north: Float(-(middle.y - origin.y) / metre))
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(id) \(full)", within = full ? 0.02 : 0.02 + item.reach
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: within, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: within, name)
                let ups = model.vertices.map { $0.z - item.floor - item.lean($0.x, $0.y) }
                XCTAssertEqual(try XCTUnwrap(ups.max()), item.tip.up, accuracy: within, name)
                guard full else { continue }
                XCTAssertTrue(zip(model.vertices, ups).contains {
                    abs($0.x + shift.east - item.tip.east) < 0.02 && abs($0.y + shift.north - item.tip.north) < 0.02 && abs($1 - item.tip.up) < 0.02
                }, name)
            }
        }
    }

    /// Their windows are lit after dark, and nothing else: Arktikum's
    /// gallery both its walls and the sloping panes of its vault, which are
    /// of a colour of their own (all but the crown: glass that lies flatter
    /// than 45° is plain on every landmark).
    func testTheirGlassIsLit() {
        for item in Self.all {
            for full in [true, false] {
                let panes = item.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass }, item.landmark.id)
                XCTAssertEqual(Set(panes.map(\.color)), item.glass, "\(item.landmark.id) \(full)")
            }
        }
        for full in [true, false] {
            let model = Self.arktikum.landmark.model(full: full)
            func area(_ holds: (Map3DVertex) -> Bool) -> Float {
                stride(from: 0, to: model.indices.count - 2, by: 3).reduce(0) { sum, at in
                    let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
                    guard a.color == Map3DPalette.bridge, holds(a) else { return sum }
                    return sum + Map3DPoint(b.x - a.x, b.y - a.y, b.z - a.z).cross(Map3DPoint(c.x - a.x, c.y - a.y, c.z - a.z)).length / 2
                }
            }
            let lit = area { $0.layer != LandmarkMesh.plain }, all = area { _ in true }
            print("DECISION-1965 Arktikum's vault \(full): \(lit) m² of \(all) m² lit")
            XCTAssertGreaterThan(lit, all * 0.4, "the vault's sides glow")
        }
    }

    /// Every foot goes on down into the ground the map draws, and that
    /// ground is under their thresholds and paving, Pilke's entrance on its
    /// street and the ski jumps' inruns. Pilke's entrance and the judges'
    /// tower are not up in the air either.
    func testTheyStandOnTheGround() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            var (builder, _, centre) = try Self.scene(item)
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
            let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
            XCTAssertNil(footing.plinth, id)
            func ground(_ v: Map3DVertex) -> Float { builder.drawnGround(x: centre.x + v.x, z: centre.z - v.y) - footing.ground }
            var least = Float.infinity
            for model in [near, landmark.model(full: false)] {
                for foot in model.vertices where foot.z - item.floor - item.lean(foot.x, foot.y) < -0.2 { least = min(least, ground(foot) - foot.z) }
            }
            var over = -Float.infinity, under = -Float.infinity, at = SIMD2<Float>()
            let decks = Self.spots(of: near) { item.deck.contains($0.z - item.floor - item.lean($0.x, $0.y)) }
            XCTAssertGreaterThan(decks.count, 20, id)
            for spot in decks {
                let high = ground(spot) - spot.z
                if high > over { (over, at) = (high, SIMD2(spot.x, spot.y)) }
                under = max(under, -high)
            }
            print("DECISION-1965 \(id): its feet at least \(least) m in the ground, the ground at most \(over) m over its floors (at \(at)) and \(under) m under them")
            XCTAssertGreaterThan(least, 0.1, "\(id): in the air")
            XCTAssertLessThan(over, 0, "\(id): the ground over its floors")
        }
    }

    /// No street and no building the game still draws under anything of
    /// theirs, their own outlines not drawn again, and nothing else taken
    /// from beside them: the shed behind Pilke stays. Kantatie 79 passes
    /// between Arktikum's two halves in the open, over 30 m wide.
    func testOnTheMap() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi)), ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let tiles = try BaseMapTiles(data: XCTUnwrap(ground.baseMap))
        let footprints = try FootprintTiles(data: Data(contentsOf: XCTUnwrap(pack.buildingsFile), options: .alwaysMapped))
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            var (builder, frame, centre) = try Self.scene(item)
            // Its neighbour a landmark too (Arktikum and Pilke), alone here.
            let built = builder.addHongKongLandmarks(frame: frame)
            XCTAssertTrue(built.contains(id), id)
            let near = landmark.model(full: true)
            // Each place once: many corners stand over one another.
            let points = Set([near, landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, nearest = Float.infinity, clear = (left: Float.infinity, right: Float.infinity)
            for road in map.groundRoads {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = SIMD2(Float(a.x) - centre.x, -Float(a.z) + centre.z), to = SIMD2(Float(b.x) - centre.x, -Float(b.z) + centre.z)
                    guard Map3DScene.Builder.distance(.zero, Map3DPoint(from.x, 0, -from.y), Map3DPoint(to.x, 0, -to.y)) < 250 else { continue }
                    streets += 1
                    let least = Self.distance(from, to, to: near)
                    nearest = min(nearest, least)
                    XCTAssertGreaterThan(least, road.kind.width(ramp: road.isRamp) / 2, "\(id): on a \(road.kind) road")
                    guard id == Self.arktikum.landmark.id, road.kind == .primary, least < 12 else { continue }
                    // Kantatie 79 where it passes between the halves: how
                    // far from its middle the model is on either side.
                    let way = (to - from) / ((to - from) * (to - from)).sum().squareRoot(), long = ((to - from) * way).sum()
                    for v in near.vertices {
                        let p = SIMD2(v.x, v.y) - from, along = (p * way).sum(), side = p.x * way.y - p.y * way.x
                        guard along > -10, along < long + 10 else { continue }
                        if side < 0 { clear.left = min(clear.left, -side) } else { clear.right = min(clear.right, side) }
                    }
                }
            }
            if id == Self.arktikum.landmark.id {
                print("DECISION-1965 Kantatie 79: \(clear) m clear of its middle")
                XCTAssertGreaterThan(min(clear.left, clear.right), 6.5, "Kantatie 79, drawn 9 m wide")
                XCTAssertGreaterThan(clear.left + clear.right, 30, "Kantatie 79's gap")
                XCTAssertTrue((clear.left + clear.right).isFinite, "Kantatie 79 passes between its halves")
            }
            // The ski jumps' hill has none the map draws.
            XCTAssertGreaterThan(streets, id == Self.skiJump.landmark.id ? -1 : 5, "\(id): the streets round it")

            builder.target = .near
            let placed = Self.triangles(builder)
            var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) - Map3DPoint(centre.x, 0, centre.z) }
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
            print("DECISION-1965 \(id): a street's middle \(nearest) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 250 m")
            // Arktikum's two and Pilke's one stand side by side.
            let pair = [Self.arktikum, Self.pilke], own = pair.contains { $0.landmark.id == id } ? pair.map(\.gone).reduce(0, +) : item.gone
            XCTAssertEqual(gone.count, own, "\(id): its own outlines and no other")
            XCTAssertGreaterThan(stays.count, 0, id)
            for spot in landmark.keeps {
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
            guard a.nz > 0.7, holds(a), holds(b), holds(c) else { continue }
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
