import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1963: Hanshin Koshien Stadium, the studio's model: as it was
/// passed, over the very ground it was surveyed on, its walls down into
/// the ground and its field clear of it, no street or viaduct through it,
/// the real buildings it is made from not drawn again in it and the
/// buildings joined to it kept. (`Map3DLandmarkRegistryTests` holds its
/// hashes, size and budgets.)
final class Map3DHanshinKoshienStadiumTests: XCTestCase {
    private static let landmark = Map3DHanshinKoshienStadium.registration
    /// The studio's origin, from which it measured everything: on the
    /// outfield, 53 m south of home plate.
    private static let origin = (latitude: 34.7213, longitude: 135.3616)
    /// The street over the lowest foot of its model.
    private static let floor: Float = 1

    /// Every triangle kept, and the model within a centimetre of where the
    /// studio measured it: its box, its floodlights' top, home plate in
    /// the north and the scoreboard in the south. The registration is at
    /// the middle of its footprint, 3.16 m east and 7.53 m north of the
    /// studio's origin; the model stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "kansai")
        let shift = try Self.shift()
        XCTAssertEqual(shift.east, 3.16, accuracy: 0.01)
        XCTAssertEqual(shift.north, 7.53, accuracy: 0.01)
        for full in [true, false] {
            // The far model's stands have fewer corners.
            let model = landmark.model(full: full), within: Float = full ? 0.011 : 0.35
            XCTAssertEqual(model.indices.count / 3, full ? 5_596 : 2_188)
            let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
            XCTAssertEqual(try XCTUnwrap(xs.min()), -108.52, accuracy: within, "\(full)")
            XCTAssertEqual(try XCTUnwrap(xs.max()), 114.84, accuracy: within, "\(full)")
            XCTAssertEqual(try XCTUnwrap(ys.min()), -105.06, accuracy: within, "\(full)")
            XCTAssertEqual(try XCTUnwrap(ys.max()), 120.12, accuracy: within, "\(full)")
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()) - Self.floor, 44.15, accuracy: 0.011, "\(full)")
            let soil = model.vertices.filter { $0.color == Map3DPalette.arcade }.map { $0.y + shift.north }
            XCTAssertGreaterThan(try XCTUnwrap(soil.min()), 3, "\(full): the infield north of the origin")
            let clock = model.vertices.filter { $0.color == Map3DPalette.slateRoofTile && $0.z - Self.floor > 26 && $0.z - Self.floor < 29 }
            XCTAssertLessThan(try XCTUnwrap(clock.map { $0.y + shift.north }.min()), -95, "\(full): the scoreboard's clock in the south")
        }
    }

    /// The front hall and the boxes' row of windows are glass, all upright,
    /// lit after dark; nothing else is.
    func testOnlyTheWindowsAreGlass() {
        for full in [true, false] {
            let panes = Self.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 })
            XCTAssertEqual(Set(panes.map(\.color)), [Map3DPalette.paneSky], "\(full)")
        }
    }

    /// Wherever a game on Kansai's map begins its ground is the same
    /// (one anchor, unlike Taiwan's): from each of the map's beginnings
    /// every foot goes on down into it, read as the surveys are and as the
    /// map draws it, levelled (decision 737), and as drawn it is under all
    /// of the field.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark, near = landmark.model(full: true)
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let feet = [near, landmark.model(full: false)].flatMap { $0.vertices.filter { $0.z < 0.05 } }
        XCTAssertGreaterThan(feet.count, 100)
        // The slab the stands and the field lie on.
        let slab = Self.spots(of: near) { $0.z < Self.floor + 0.05 }
        XCTAssertGreaterThan(slab.count, 5_000)
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            for drawn in [false, true] {
                var (builder, centre) = try Self.scene(ground, start: start, drawn: drawn)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                XCTAssertNil(footing.plinth)
                let least = feet.map { builder.drawnGround(x: centre.x + $0.x, z: centre.z - $0.y) - footing.ground - $0.z }.min() ?? 0
                let over = slab.map { builder.drawnGround(x: centre.x + $0.x, z: centre.z - $0.y) - footing.ground - $0.z }.max() ?? 0
                if seen.insert([least, over]).inserted {
                    print("DECISION-1963 from \(start) \(drawn ? "drawn" : "surveyed"): its feet at least \(least) m in the ground, the ground at most \(over) m over its slab")
                }
                XCTAssertGreaterThan(least, 0.1, "in the air")
                // The scene draws only the levelled one.
                if drawn { XCTAssertLessThan(over, 0, "the ground over its field") }
            }
        }
    }

    /// No street or viaduct through it (the expressway on its viaduct and
    /// the highway under it pass its north-eastern corner); the five real
    /// outlines it is made from not drawn again and nothing else taken from
    /// beside it, not even the two buildings joined to its walls; and the
    /// infield the base map has as sand under its field.
    func testOnTheMap() throws {
        let landmark = Self.landmark, near = landmark.model(full: true)
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var (builder, _) = try Self.scene(ground, start: 0, drawn: true)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let base = try XCTUnwrap(ground.baseMaps.first)
        let tiles = try BaseMapTiles(data: base, cities: Array(ground.baseMaps.dropFirst()))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var clear = Float.infinity, viaduct = Float.infinity, streets = 0
        for road in map.roads {
            let half = road.kind.width(ramp: road.isRamp) / 2
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = SIMD2(Float(a.x), -Float(a.z)), to = SIMD2(Float(b.x), -Float(b.z))
                guard Map3DScene.Builder.distance(.zero, Map3DPoint(from.x, 0, -from.y), Map3DPoint(to.x, 0, -to.y)) < 250 else { continue }
                streets += 1
                let gap = Self.distance(from, to, to: near) - half
                if road.bridgeLevel > 0 { viaduct = min(viaduct, gap) } else { clear = min(clear, gap) }
            }
        }
        XCTAssertGreaterThan(streets, 20, "the streets round it")
        XCTAssertGreaterThan(clear, 1, "on a street")
        XCTAssertGreaterThan(viaduct, 1, "in a viaduct")

        // What the base map lays under it, over the drawn ground.
        let slab = Self.spots(of: near) { $0.z < Self.floor + 0.05 }
        let standing = builder.drawnGround(x: 0, z: 0) - landmark.sink
        var covered = 0
        for area in map.areas {
            let ring = area.rings[0].map { Map3DPoint(Float($0.x), 0, Float($0.z)) }
            for spot in slab where Self.inside(spot.x, spot.y, ring) {
                covered += 1
                XCTAssertGreaterThan(standing + spot.z, builder.drawnGround(x: spot.x, z: -spot.y) + Map3DScene.Builder.lift(of: area.cover) + 0.05, "\(area.cover) over its field")
            }
        }
        XCTAssertGreaterThan(covered, 1_000, "the infield's sand")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let points = Set([near, landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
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
            // The two joined to its walls reach a little way into them.
            let within = points.filter { Self.inside($0.x, $0.y, ring) }
            let depth = within.map { spot in
                zip(ring, ring.dropFirst() + ring.prefix(1)).map { Map3DScene.Builder.distance(Map3DPoint(spot.x, 0, -spot.y), $0, $1) }.min() ?? 0
            }.max() ?? 0
            if !within.isEmpty { print("DECISION-1963: \(within.count) of its points up to \(depth) m inside the building at \(middle.x), \(-middle.z)") }
            let joined = landmark.keeps.contains { Self.inside($0.east, $0.north, ring) }
            XCTAssertLessThanOrEqual(depth, joined ? 1 : 0, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-1963: a street's edge \(clear) m away, a viaduct's \(viaduct) m; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 250 m")
        XCTAssertEqual(gone.count, 5, "its own outlines and no other")
        XCTAssertGreaterThan(stays.count, 50)
        XCTAssertEqual(landmark.keeps.count, 2)
        for spot in landmark.keeps {
            XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "the building at \(spot)")
        }
    }

    /// From the studio's origin to where it is registered, in the game's
    /// own metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The scene round it, its middle at the scene's, in a game begun at
    /// the map's `start`th place; `drawn`: its ground as the map draws it,
    /// levelled and let down to its water.
    private static func scene(_ ground: OverseasGround, start: Int, drawn: Bool) throws -> (Map3DScene.Builder, Map3DPoint) {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        if drawn {
            builder.state.water.grid = ground.water
            builder.levelGround(under: world.railwaySnapshot())
        }
        return (builder, builder.point(x: at.x, y: at.y, height: 0))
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
