import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2211: the Fo Guang Shan Buddha Memorial Center, the studio's
/// second models: ten landmarks (the Buddha, the hall with its walks, eight
/// pagodas) that stand as one precinct, fitted to one another as they were
/// passed, on one level wherever the game began, the hills beside them left
/// as they are, no street through them, and of the real buildings only their
/// own not drawn again. (`Map3DLandmarkRegistryTests` holds their hashes,
/// sizes and budgets.)
final class Map3DFoGuangShanTests: XCTestCase {
    private static let hall = Map3DFoGuangShanMainHall.registration
    private static let buddha = Map3DFoGuangShanBuddha.registration
    private static let units = Map3DLandmarkRegistry.landmarks.filter { $0.id.hasPrefix("fgs-") }
    private static let level: Float = 60.5
    /// Each unit's near and far model.
    private static let models = Dictionary(uniqueKeysWithValues: units.map { ($0.id, [$0.model(full: true), $0.model(full: false)]) })

    /// Every triangle kept; each model's near and far one in one box round
    /// its own place, its foot 2 m in the ground; the Buddha 86.5 m over the
    /// plaza; no glass.
    func testTheModelsAreAsTheyWerePassed() throws {
        XCTAssertEqual(Self.units.map(\.id), ["fgs-big-buddha", "fgs-main-hall"] + (1...8).map { "fgs-pagoda-\($0)" })
        let triangles = ["fgs-big-buddha": [6_162, 2_348], "fgs-main-hall": [11_944, 4_480]]
        let tops: [String: Float] = ["fgs-big-buddha": 86.5, "fgs-main-hall": 44]
        for unit in Self.units {
            XCTAssertEqual(unit.map, "taiwan", unit.id)
            XCTAssertFalse(unit.takesDefaultPlinth, unit.id)
            let pair = try XCTUnwrap(Self.models[unit.id])
            XCTAssertEqual(pair.map { $0.indices.count / 3 }, triangles[unit.id] ?? [1_800, 634], unit.id)
            for model in pair {
                let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
                for (values, size) in [(xs, unit.size.x), (ys, unit.size.y)] {
                    XCTAssertEqual(try XCTUnwrap(values.min()), -size / 2, accuracy: 0.03, unit.id)
                    XCTAssertEqual(try XCTUnwrap(values.max()), size / 2, accuracy: 0.03, unit.id)
                }
                XCTAssertEqual(try XCTUnwrap(zs.min()), 0, unit.id)
                XCTAssertEqual(try XCTUnwrap(zs.max()) - 2, tops[unit.id] ?? 38, accuracy: 0.02, unit.id)
                XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, unit.id)
            }
        }
    }

    /// A map is true to size at its own middle, so what is 330 m apart here
    /// stands a little nearer or farther. On a 16 km map of this place and on
    /// those of the whole island: all of it is inside the line round the
    /// level ground, the terrace never in the hall nor more than 6.5 m from
    /// it, and each walk's ramp ends on its pagoda's terrace, within a metre
    /// of its edge.
    func testTheyMeetAsOnePrecinct() throws {
        let ring = try XCTUnwrap(Map3DFoGuangShan.ground.level).outline.map { (x: Double($0.east), y: Double($0.north)) }
        for start in Start.allCases {
            let place = try Self.scene(start, half: 500)
            var plans: [String: [[Face]]] = [:]
            for unit in Self.units {
                let pair = try XCTUnwrap(Self.models[unit.id]).map { Self.plan(of: $0, at: place.spots[unit.id]!) }
                plans[unit.id] = pair
                let corners = Set(pair.joined().flatMap(\.corners))
                XCTAssertTrue(corners.allSatisfy { Map3DOceanParkRides.contains(ring, x: Double($0.x), y: Double($0.y)) }, "\(start): \(unit.id) off the level ground")
            }
            for full in [0, 1] {
                let hall = plans[Self.hall.id]![full], corners = Set(hall.flatMap(\.corners))
                for unit in Self.units where unit.id != Self.hall.id {
                    let plan = plans[unit.id]![full], gap = Self.gap(hall, plan)
                    guard unit.id != Self.buddha.id else {
                        print("DECISION-2211 \(start): the terrace \(gap) m from the hall")
                        XCTAssertGreaterThan(gap, 0.5, "\(start): the terrace in the hall")
                        XCTAssertLessThan(gap, 6.5, "\(start): the terrace apart from the hall")
                        continue
                    }
                    // How far a ramp's end is onto the pagoda's terrace, an
                    // upright rectangle turned with the avenue.
                    let edge = Self.hull(plan), inside = corners.filter { Self.inside($0, edge) }
                    let on = inside.map { p in zip(edge, edge.dropFirst() + edge.prefix(1)).map { Self.distance(p, $0, $1) }.min() ?? 0 }.max() ?? 0
                    print("DECISION-2211 \(start) \(unit.id) \(full == 0 ? "near" : "far"): \(gap) m from its ramp, which is \(on) m on it")
                    XCTAssertLessThan(gap, 0.25, "\(start): \(unit.id) apart from its ramp")
                    XCTAssertLessThan(on, 1, "\(start): a ramp through \(unit.id)")
                }
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At every one of 19 beginnings all ten stand at
    /// one height, the ground the map draws under them is that level from end
    /// to end, all their paving is over it, and their feet are down in it.
    /// (On its own ground each, the pagodas stood up to 13 m apart from the
    /// plaza.) The ground 200 m and more from the precinct keeps its height
    /// to about a metre.
    func testTheyStandOnOneLevelWhereverTheGameBegan() throws {
        let ring = try XCTUnwrap(Map3DFoGuangShan.ground.level).outline.map { (x: Double($0.east), y: Double($0.north)) }
        var before: (Float, Float) = (.infinity, -.infinity), slope: Float = 0
        let starts = (0..<16).map { (Start.here, Double($0 % 4) * 16, Double($0 / 4) * 16) } + [(.island, 0, 0), (.taipei, 0, 0), (.kaohsiung, 0, 0)]
        var moved: [Int: (by: Float, at: String)] = [:]
        for (step, (start, east, north)) in starts.enumerated() {
            let plain = try Self.scene(start, east: east, north: north, half: 700, levelled: false)
            let place = try Self.scene(start, east: east, north: north, half: 700)
            var builder = place.builder, was = plain.builder
            for unit in Self.units {
                let near = try XCTUnwrap(Self.models[unit.id])[0], centre = place.spots[unit.id]!
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: unit.sink, deck: nil, registration: unit)
                XCTAssertNil(footing.plinth, unit.id)
                XCTAssertEqual(footing.ground, Self.level - Map3DFoGuangShan.sink, accuracy: 0.001, "\(unit.id) at \(step)")
            }
            for east in stride(from: -560.0, through: 480, by: 10) {
                for north in stride(from: -340.0, through: 350, by: 10) {
                    let at = place.spots[Self.hall.id]!, x = at.x + Float(east), z = at.z - Float(north)
                    let now = builder.drawnGround(x: x, z: z)
                    if Map3DOceanParkRides.contains(ring, x: east, y: north) {
                        XCTAssertEqual(now, Self.level, accuracy: 0.001, "\(step): \(east), \(north)")
                        let old = was.drawnGround(x: x, z: z)
                        before = (min(before.0, old), max(before.1, old))
                    } else {
                        // The steepest of the ground let down or up to it.
                        slope = max(slope, abs(builder.drawnGround(x: x + 5, z: z) - builder.drawnGround(x: x - 5, z: z)) / 10)
                        let away = Int(Self.away(ring, east, north) / 20) * 20
                        let old = was.drawnGround(x: x, z: z)
                        if abs(now - old) > moved[away]?.by ?? 0 { moved[away] = (abs(now - old), "\(step) \(east),\(north) \(old)>\(now)") }
                    }
                }
            }
        }
        XCTAssertLessThan(moved.filter { $0.key >= 200 }.map(\.value.by).max() ?? 0, 1.1)
        print("DECISION-2211 the ground under it was \(before.0) to \(before.1) m; round it now at most \(slope) up a metre; moved by how far away \(moved.sorted { $0.key < $1.key })")
        for unit in Self.units {
            for model in try XCTUnwrap(Self.models[unit.id]) {
                var lowest = Float.infinity
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    guard corners.allSatisfy({ $0.nz > 0.9 }) else { continue }
                    lowest = min(lowest, corners.map(\.z).min()!)
                }
                print("DECISION-2211 \(unit.id): its lowest paving \(lowest - unit.sink) m over the level")
                XCTAssertGreaterThan(lowest - unit.sink, 0, unit.id)
            }
        }
    }

    /// On the map: no street through any of it; and of the real buildings,
    /// its own and no other left out, none of the others under anything of
    /// it.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let place = try Self.scene(half: 600)
        var builder = place.builder
        let built = builder.addHongKongLandmarks(frame: place.frame)
        XCTAssertTrue(built.isSuperset(of: Self.units.map(\.id)))
        let plan = Self.units.flatMap { Self.plan(of: Self.models[$0.id]![0], at: place.spots[$0.id]!) }
        let map = Map3DBaseMap(tiles: tiles, frame: place.frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var clear = Float.infinity, streets = 0
        for road in map.groundRoads {
            let half = road.kind.width(ramp: road.isRamp) / 2
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = SIMD2(Float(a.x), -Float(a.z)), to = SIMD2(Float(b.x), -Float(b.z))
                streets += 1
                let gap = Self.gap([Face(from, to, to)], plan) - half
                if gap < 0 { print("DECISION-2211 a \(road.kind) \(gap) m at \(from) to \(to)") }
                clear = min(clear, gap)
            }
        }
        XCTAssertGreaterThan(clear, 0, "on a street")
        XCTAssertGreaterThan(streets, 20, "the streets round it")
        let points = Set(plan.flatMap(\.corners))
        let covers = Set(map.areas.filter { area in
            area.rings.first.map { Self.holds($0.map { SIMD2(Float($0.x), -Float($0.z)) }, points) } ?? false
        }.map(\.cover))
        // The lowest paving is 0.2 m over the ground.
        XCTAssertLessThan(try XCTUnwrap(covers.map(Map3DScene.Builder.lift(of:)).max()), 0.2, "\(covers) over the paving")

        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [[SIMD2<Float>]] = []
        for building in Map3DFootprints(tiles: footprints, frame: place.frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
            // Drawn by the scene itself, one at a time.
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(ring.reduce(.zero, +) / Float(ring.count))
                continue
            }
            stays.append(ring)
            XCTAssertFalse(Self.holds(ring, points), "in the building at \(ring[0])")
        }
        // The light tower, the Buddha, its terrace and the two links beside
        // it; the hall, its four stupas, the walks before it (two), the bell
        // and drum towers and the walks by the pagodas (two); the pagodas.
        let own: [SIMD2<Float>] = [
            SIMD2(-319.7, 122.1), SIMD2(-346.1, 129.8), SIMD2(-276.8, 103.6), SIMD2(-273.3, 125.5), SIMD2(-289.3, 83.6),
            SIMD2(-210.0, 74.8), SIMD2(-240.7, 134.1), SIMD2(-160.3, 108.0), SIMD2(-272.1, 53.3), SIMD2(-192.0, 22.3),
            SIMD2(-122.4, 92.7), SIMD2(-154.0, 7.4), SIMD2(-40.5, 69.4), SIMD2(-78.1, -29.2), SIMD2(97.0, 5.3), SIMD2(69.1, -72.1),
            SIMD2(-2.3, -50.2), SIMD2(29.3, 37.4), SIMD2(58.7, -73.0), SIMD2(88.3, 13.8), SIMD2(119.5, -93.4), SIMD2(150.0, -9.2),
            SIMD2(179.6, -116.5), SIMD2(210.8, -31.5),
        ]
        // Within 500 m: the scene draws none beyond its own region.
        gone.removeAll { ($0 * $0).sum() > 250_000 }
        stays.removeAll { ($0[0] * $0[0]).sum() > 250_000 }
        XCTAssertEqual(gone.count, own.count, "its own outlines and no other")
        for middle in own {
            XCTAssertEqual(gone.filter { (($0 - middle) * ($0 - middle)).sum() < 1 }.count, 1, "its own outline at \(middle)")
        }
        print("DECISION-2211 the nearest street's edge \(clear) m away, on \(covers); \(stays.count) drawn, not drawn \(gone.count): \(gone)")
    }

    // MARK: Measures

    /// The map of a game: 16 km round the precinct, the whole of Taiwan's,
    /// or the island bought tile by tile from Taipei's or Kaohsiung's main
    /// station.
    private enum Start: CaseIterable {
        case here, island, taipei, kaohsiung
    }

    /// A triangle seen from above, metres east and north of the hall's
    /// middle, and the box round it.
    private struct Face {
        let corners: [SIMD2<Float>]
        let low: SIMD2<Float>, high: SIMD2<Float>

        init(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) {
            corners = [a, b, c]
            low = pointwiseMin(pointwiseMin(a, b), c)
            high = pointwiseMax(pointwiseMax(a, b), c)
        }

        func isNear(_ other: Face, _ reach: Float) -> Bool {
            low.x - reach < other.high.x && other.low.x - reach < high.x && low.y - reach < other.high.y && other.low.y - reach < high.y
        }
    }

    /// The faces of a model that stands on `centre`.
    private static func plan(of model: LandmarkMesh, at centre: Map3DPoint) -> [Face] {
        let places = model.vertices.map { SIMD2(centre.x + $0.x, $0.y - centre.z) }
        return stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            Face(places[Int(model.indices[at])], places[Int(model.indices[at + 1])], places[Int(model.indices[at + 2])])
        }
    }

    /// How far two plans are apart, 0 where one is on the other; infinite
    /// beyond 20 m.
    private static func gap(_ one: [Face], _ other: [Face]) -> Float {
        func around(_ faces: [Face]) -> Face {
            Face(faces.map(\.low).reduce(faces[0].low, pointwiseMin), faces.map(\.high).reduce(faces[0].high, pointwiseMax), faces[0].low)
        }
        let whole = around(one)
        let others = other.filter { whole.isNear($0, 20) }
        guard !others.isEmpty else { return .infinity }
        let rest = around(others)
        var least: Float = 20
        for a in one where rest.isNear(a, 20) {
            for b in others where a.isNear(b, least) {
                if inside(a.corners[0], b.corners) || inside(b.corners[0], a.corners) { return 0 }
                for i in 0..<3 {
                    for j in 0..<3 {
                        let (p, q, r, s) = (a.corners[i], a.corners[(i + 1) % 3], b.corners[j], b.corners[(j + 1) % 3])
                        if crosses(p, q, r, s) { return 0 }
                        least = min(least, distance(p, r, s), distance(q, r, s), distance(r, p, q), distance(s, p, q))
                    }
                }
            }
        }
        return least < 20 ? least : .infinity
    }

    /// The convex line round a plan.
    private static func hull(_ faces: [Face]) -> [SIMD2<Float>] {
        let points = Set(faces.flatMap(\.corners)).sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func half(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
            var line: [SIMD2<Float>] = []
            for p in points {
                while line.count > 1, case let (a, b) = (line[line.count - 2], line[line.count - 1]),
                      (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) <= 0 { line.removeLast() }
                line.append(p)
            }
            return line.dropLast()
        }
        return half(points) + half(points.reversed())
    }

    /// Whether any of `points` is inside `ring`.
    private static func holds(_ ring: [SIMD2<Float>], _ points: Set<SIMD2<Float>>) -> Bool {
        let low = ring.reduce(ring[0], pointwiseMin), high = ring.reduce(ring[0], pointwiseMax)
        return points.contains { $0.x >= low.x && $0.x <= high.x && $0.y >= low.y && $0.y <= high.y && inside($0, ring) }
    }

    private static func distance(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let way = b - a, length = (way * way).sum()
        let along = length > 0 ? min(max(((p - a) * way).sum() / length, 0), 1) : 0
        let off = p - (a + way * along)
        return (off * off).sum().squareRoot()
    }

    private static func crosses(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) -> Bool {
        func side(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ r: SIMD2<Float>) -> Float { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0
    }

    private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        Map3DOceanParkRides.contains(ring.map { (x: Double($0.x), y: Double($0.y)) }, x: Double(p.x), y: Double(p.y))
    }

    private static func away(_ ring: [(x: Double, y: Double)], _ x: Double, _ y: Double) -> Float {
        let p = SIMD2(Float(x), Float(y)), corners = ring.map { SIMD2(Float($0.x), Float($0.y)) }
        return zip(corners, corners.dropFirst() + corners.prefix(1)).map { distance(p, $0, $1) }.min() ?? .infinity
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static let waterGrid = Result {
        try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
    }

    /// The scene round the hall in a game begun at `start`, `east` and
    /// `north` metres from there, its ground as the map draws it, and where
    /// each of the ten stands.
    private static func scene(_ start: Start = .here, east: Double = 0, north: Double = 0, half: Double, levelled: Bool = true)
        throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame, spots: [String: Map3DPoint]) {
        var world: GameWorld
        switch start {
        case .here:
            let degree = 111_319.49
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: hall.latitude + north / degree,
                                                 longitudeDegrees: hall.longitude + east / (degree * cos(hall.latitude * .pi / 180))))
            let bounds = GameWorld.newGameBounds
            world = GameWorld.newGame(anchor: anchor, land: [], water: try waterGrid.get().cells(frame: RealWorldFrame(anchor: anchor, bounds: bounds), bounds: bounds))
        case .island:
            world = GameWorld.newWholeTaiwanGame()
        case .taipei, .kaohsiung:
            let pick = start == .taipei ? (25.0478, 121.5170) : (22.6394, 120.3025)
            let expansion = try XCTUnwrap(RealWorldExpansion(around: XCTUnwrap(GeoAnchor(latitudeDegrees: pick.0, longitudeDegrees: pick.1))))
            world = GameWorld.newRealWorldExpansionGame(expansion, ridersStep: 1_000)
        }
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: hall.latitude, longitude: hall.longitude), reach = half * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        let snapshot = world.railwaySnapshot()
        builder.state.water.grid = try waterGrid.get()
        if levelled { builder.keepLevelledSitesDry(frame: frame, under: snapshot) }
        builder.levelGround(under: snapshot)
        if levelled { builder.fixLevelledSites(frame: frame, under: snapshot) }
        let spots = units.map { unit in
            let spot = frame.worldPosition(latitude: unit.latitude, longitude: unit.longitude)
            return (unit.id, builder.point(x: spot.x, y: spot.y, height: 0))
        }
        return (builder, frame, Dictionary(uniqueKeysWithValues: spots))
    }
}
