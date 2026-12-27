import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1987: Sofukuji and Suwa Shrine in Nagasaki, the studio's models
/// down two hillsides: as they were passed, over the very ground they were
/// surveyed on; every terrace and stair of theirs open to the sky (the map's
/// ground cut away where it lay over them) and none in the air, before and
/// after the tram below them is bought; the streets, the real buildings
/// beside them and the ground outside their terraces left as they were.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DNagasakiTemplesTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// Its box, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its highest point near and far, metres east and north of that
        /// origin and over its hall's paving.
        let tips: (near: SIMD3<Float>, far: SIMD3<Float>)
        /// Its hall's paving over its foot.
        let floor: Float
        /// Its number among the sights (``AttractionCatalog``) and its name.
        let sight: String, name: String
        /// How many real buildings within 150 m are not drawn, and at least
        /// how many are.
        let gone: Int, stay: Int
    }

    private static let sofukuji = Model(
        landmark: Map3DNagasakiSofukuji.registration, latitude: 32.7425588, longitude: 129.8835169, near: 4_500, far: 1_898,
        west: -76.82, east: 29.19, south: -52.11, north: 25.53,
        tips: ([2.02, -5.05, 13.04], [2.02, -5.05, 13.04]), floor: 16, sight: "jp76", name: "崇福寺", gone: 7, stay: 100)
    private static let suwa = Model(
        landmark: Map3DNagasakiSuwaShrine.registration, latitude: 32.75416, longitude: 129.88172, near: 3_998, far: 1_696,
        west: -35.97, east: 166.63, south: -141.53, north: 53.39,
        tips: ([-10.86, 34.12, 17.30], [-1.63, 43.35, 17.30]), floor: 37, sight: "jp77", name: "諏訪神社", gone: 6, stay: 100)
    private static let all = [sofukuji, suwa]

    /// Every triangle kept, and each model within a centimetre or two of
    /// where the studio measured it: its box and its highest point. Both are
    /// registered at the middle of their footprint, tens of metres from the
    /// studio's origin, and stand where they would at that origin; and each
    /// is the sight of its name.
    func testTheyStandAsSurveyed() throws {
        for item in Self.all {
            let landmark = item.landmark, shift = try Self.shift(item)
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "fukuoka")
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: 0.02, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: 0.02, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: 0.02, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: 0.02, name)
                let tip = full ? item.tips.near : item.tips.far, top = model.vertices.map(\.z).max() ?? 0
                XCTAssertEqual(top - item.floor, tip.z, accuracy: 0.011, name)
                XCTAssertTrue(model.vertices.contains {
                    abs($0.x + shift.east - tip.x) < 0.02 && abs($0.y + shift.north - tip.y) < 0.02 && $0.z == top
                }, name)
                XCTAssertTrue(model.vertices.allSatisfy { !$0.isWindow }, "\(name) has no glass")
            }
            let sight = try XCTUnwrap(AttractionCatalog.japanSpots.first { $0.id == item.sight })
            XCTAssertTrue(sight.name.contains(item.name), sight.name)
            XCTAssertEqual(sight.latitude, item.latitude, accuracy: 0.000_1)
            XCTAssertEqual(sight.longitude, item.longitude, accuracy: 0.000_1)
        }
    }

    /// Each terrace is a convex piece of one plane, inside the model's box
    /// but for a pond, a path or ground of its own beside it (decisions 2041
    /// and 2061).
    func testTheTerracesArePlanes() {
        for landmark in Map3DLandmarkRegistry.landmarks where !landmark.terraces.isEmpty {
            for (index, terrace) in landmark.terraces.enumerated() {
                let name = "\(landmark.id) \(index)", ring = terrace.ring
                XCTAssertGreaterThanOrEqual(ring.count, 3, name)
                XCTAssertTrue(terrace.open.allSatisfy(ring.indices.contains), name)
                for corner in ring {
                    XCTAssertEqual(terrace.floor(x: corner.x, y: corner.y), corner.z, accuracy: 0.03, name)
                    // Decision 2122: a garden's whole pond, 240 m long,
                    // with the shrine at its north end.
                    // Decision 2317: a river gorge (`.stream`/`.bank`) cut
                    // ~130 m upstream and down so the bridge's arch clears the
                    // map's 64 m river.
                    let beyond: Float = switch terrace.surface {
                    case nil: 0.5
                    case .water, .islet: 240
                    case .stream, .bank: 100
                    default: 60
                    }
                    XCTAssertLessThan(abs(corner.x), landmark.size.x / 2 + beyond, name)
                    XCTAssertLessThan(abs(corner.y), landmark.size.y / 2 + beyond, name)
                    XCTAssertTrue((0...landmark.size.z).contains(corner.z), name)
                }
                let middle = ring.reduce(SIMD2<Float>.zero) { $0 + SIMD2($1.x, $1.y) / Float(ring.count) }
                XCTAssertTrue(terrace.holds(x: middle.x, y: middle.y), name)
                let turns = ring.indices.map { k in
                    let a = ring[k], b = ring[(k + 1) % ring.count], c = ring[(k + 2) % ring.count]
                    return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
                }
                XCTAssertTrue(turns.allSatisfy { $0 > -0.05 } || turns.allSatisfy { $0 < 0.05 }, "\(name) convex: \(turns)")
            }
        }
        XCTAssertTrue(Set(Map3DLandmarkRegistry.landmarks.filter { !$0.terraces.isEmpty }.map(\.id)).isSuperset(of: Self.all.map(\.landmark.id)))
    }

    /// From each of Kyushu's beginnings, nothing the map lays as ground is
    /// over any terrace or stair, and each goes on down into the ground.
    func testEveryTerraceIsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get()
        for item in Self.all {
            var seen = Set<[Float]>()
            for start in ground.layout.starts.indices {
                var world = GameWorld.newOverseasGame(ground, start: start)
                try world.mapGround()
                let (builder, centre) = try Self.scene(item, world: world, heights: ground.heights, water: ground.water)
                let corners = item.landmark.terraces.flatMap(\.ring).map { builder.steadyGround(x: centre.x + $0.x, z: centre.z - $0.y) }
                guard seen.insert(corners).inserted else { continue }
                try checkTerraces(of: item, builder, centre: centre, "from \(start)")
            }
            XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
        }
    }

    /// With the Nagasaki trams bought, which hold the ground beside them at
    /// the world's own height, both still stand on terraces open to the sky,
    /// and the temple's ground has not moved.
    @MainActor
    func testTheyStandWithTheTramBought() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 3, balance: RelayKamomeTests.everyLine)
        let before = session.world
        _ = try SharedStationLayoutTests.buy([NagasakiTramTests.one, NagasakiTramTests.three], on: session)
        for item in Self.all {
            let (old, _) = try Self.scene(item, world: before, heights: session.heights, water: session.water)
            let (builder, centre) = try Self.scene(item, world: session.world, heights: session.heights, water: session.water)
            XCTAssertEqual(builder.state.terraces.stands[item.landmark.id], true)
            try checkTerraces(of: item, builder, centre: centre, "with the tram")
            func moved(_ p: (x: Float, y: Float)) -> Float {
                builder.steadyGround(x: centre.x + p.x, z: centre.z - p.y) - old.steadyGround(x: centre.x + p.x, z: centre.z - p.y)
            }
            XCTAssertEqual(moved((0, 0)), 0, "\(item.landmark.id): where it is set from")
            let most = item.landmark.terraces.flatMap(\.ring).map { moved(($0.x, $0.y)) }.min() ?? 0
            print("DECISION-1987 \(item.landmark.id): the ground under it \(most) m lower at most with the tram bought")
            XCTAssertGreaterThan(most, -3, item.landmark.id)
            let (_, built) = try Map3DStationLandmarksTests.built(round: item.landmark, world: session.world, heights: session.heights,
                                                                  railways: session.railways)
            XCTAssertTrue(built.contains(item.landmark.id), "\(built.sorted())")
        }
    }

    /// A landmark the player's track runs through is not drawn, and its
    /// terraces leave the ground whole.
    @MainActor
    func testNoGroundIsCutWhereTheTrackKeepsItOff() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 3, balance: RelayKamomeTests.everyLine)
        _ = try SharedStationLayoutTests.buy([NagasakiTramTests.one], on: session)
        let world = session.world, frame = try XCTUnwrap(RealWorldFrame(world: world))
        let real = Self.sofukuji.landmark, place = frame.worldPosition(latitude: real.latitude, longitude: real.longitude)
        let rail = try XCTUnwrap(world.railwaySnapshot().platforms.flatMap(\.points).min {
            hypot(Double($0.x) - place.x, Double($0.y) - place.y) < hypot(Double($1.x) - place.x, Double($1.y) - place.y)
        }, "the stop below the temple")
        let at = frame.coordinate(worldX: Double(rail.x), worldY: Double(rail.y))
        let moved = Map3DLandmarkRegistration(id: real.id, map: real.map, latitude: at.latitude, longitude: at.longitude, sink: real.sink,
                                              palette: real.palette, encoded: real.encoded, size: real.size, terraces: real.terraces)
        var (builder, _) = try Self.scene(Self.sofukuji, world: world, heights: session.heights, water: session.water)
        builder.state.terraces = .init()
        builder.planLandmarkTerraces(world.railwaySnapshot(), frame: frame, of: [moved])
        XCTAssertEqual(builder.state.terraces.stands, [real.id: false])
        XCTAssertTrue(builder.state.terraces.cuts.isEmpty)
        XCTAssertTrue(builder.state.terraces.walls.isEmpty)
        // And one whose ground was not cut is not set down on it.
        XCTAssertFalse(builder.addHongKongLandmarks(frame: frame).contains(real.id))
        // Decision 2041: nor where the track runs through a pond of its own
        // 50 m from it; a path there it may cross.
        var crossed = 0
        let ways: [(x: Float, y: Float)] = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        let corners: [(x: Float, y: Float)] = [(-5, -5), (5, -5), (5, 5), (-5, 5)]
        for way in ways {
            let metre = Double(WorldCoordinate.unitsPerMetre)
            let spot = frame.coordinate(worldX: Double(rail.x) - Double(way.x) * 50 * metre, worldY: Double(rail.y) + Double(way.y) * 50 * metre)
            let ring = corners.map { (x: way.x * 50 + $0.x, y: way.y * 50 + $0.y, z: Float(0)) }
            func stands(_ surface: Map3DLandmarkTerrace.Surface) -> Bool? {
                builder.state.terraces = .init()
                builder.planLandmarkTerraces(world.railwaySnapshot(), frame: frame, of: [
                    Map3DLandmarkRegistration(id: real.id, map: real.map, latitude: spot.latitude, longitude: spot.longitude, palette: [],
                                              encoded: [:], size: (10, 10, 10), terraces: [.init(ring, surface: surface)]),
                ])
                return builder.state.terraces.stands[real.id]
            }
            XCTAssertEqual(stands(.water), false)
            XCTAssertTrue(builder.state.terraces.ponds.isEmpty)
            if stands(.stone) == true { crossed += 1 }
        }
        XCTAssertGreaterThan(crossed, 0)
    }

    /// Two chunks built apart, each holding a part of a landmark, cut the
    /// same ground.
    func testChunksBuiltApartCutTheSameGround() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        for item in Self.all {
            let (whole, centre) = try Self.scene(item, world: world, heights: ground.heights, water: ground.water)
            let u = Double(WorldCoordinate.unitsPerMetre)
            for (east, south) in [(-300.0, -300.0), (300, 300), (300, -300)] {
                let x = whole.originX + east * u, y = whole.originY + south * u, half = 290 * u
                var part = Map3DScene.Builder(originX: whole.originX, originY: whole.originY,
                                              region: WorldRegion(minX: x - half, minY: y - half, maxX: x + half, maxY: y + half),
                                              world: world, heights: ground.heights)
                part.state.water.grid = ground.water
                part.levelGround(under: world.railwaySnapshot())
                part.planLandmarkTerraces(world.railwaySnapshot(), frame: RealWorldFrame(world: world))
                let (a, b) = (whole.state.terraces.cuts.pieces, part.state.terraces.cuts.pieces)
                XCTAssertEqual(a.count, b.count)
                XCTAssertFalse(a.isEmpty)
                for (one, other) in zip(a, b) {
                    XCTAssertEqual(one.ring.map(\.x), other.ring.map(\.x))
                    XCTAssertEqual(one.ring.map(\.z), other.ring.map(\.z))
                }
            }
            XCTAssertEqual(centre.x, 0)
        }
    }

    /// The streets run past and between them and none through them; their own
    /// outlines are not drawn again and nothing else is taken from beside
    /// them; nothing of the retaining walls stands on a terrace.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        for item in Self.all {
            let landmark = item.landmark, near = landmark.model(full: true), id = landmark.id
            var (builder, centre) = try Self.scene(item, world: world, heights: ground.heights, water: ground.water)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            // The streets, their real width, against the terraces.
            var streets = 0, clear = (metres: Float.infinity, at: "")
            for road in map.roads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z)))
                    for step in 0...steps {
                        let t = Double(step) / Double(steps), x = Float(a.x + (b.x - a.x) * t), y = -Float(a.z + (b.z - a.z) * t)
                        guard hypot(x, y) < 150 else { continue }
                        streets += 1
                        let reach = item.landmark.terraces.map { Self.distance(x, y, to: $0) }.min() ?? .infinity
                        if reach - Float(half) < clear.metres { clear = (reach - Float(half), "\(road.kind) at \(x) \(y)") }
                    }
                }
            }
            print("DECISION-1987 \(id): the nearest street's edge \(clear.metres) m from a terrace, \(clear.at)")
            XCTAssertGreaterThan(streets, 100, "the streets round it")
            XCTAssertGreaterThan(clear.metres, 0, "\(id): a street, \(clear.at), over a terrace")

            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            let placed = Self.triangles(builder)
            let points = Set([near, landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
            var gone: [Map3DPoint] = [], stays = 0
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 150 else { continue }
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    gone.append(middle)
                    continue
                }
                stays += 1
                let within = points.filter { Self.inside($0.x, $0.y, ring) }
                XCTAssertTrue(within.isEmpty, "\(id) in the building at \(middle.x), \(-middle.z): \(within.count) corners, \(within.first ?? .zero)")
            }
            print("DECISION-1987 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays) drawn within 150 m")
            XCTAssertEqual(gone.count, item.gone, "\(id): its own outlines and no neighbour's")
            XCTAssertGreaterThan(stays, item.stay, id)

            // The walls: round the terraces, not across them.
            let walls = try XCTUnwrap(builder.state.terraces.walls[id])
            XCTAssertLessThan(walls.triangleCount, 1_500, id)
            print("DECISION-1987 \(id): \(walls.triangleCount) triangles of walls, \(builder.state.terraces.cuts.pieces.count) cuts")
            _ = centre
        }
    }

    /// Lays the ground of `builder` and looks down on every terrace of
    /// `item` each half metre: no ground over its paving, the wall round it
    /// up to the ground beside it, and both models' walls under it reaching
    /// down into the ground.
    private func checkTerraces(of item: Model, _ planned: Map3DScene.Builder, centre: Map3DPoint, _ name: String) throws {
        let landmark = item.landmark, id = "\(landmark.id) \(name)"
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { corners in corners.contains { abs($0.x - centre.x) < 180 && abs($0.z - centre.z) < 180 } })
        let foot = max(builder.steadyGround(x: centre.x, z: centre.z), landmark.baseHeight) - landmark.sink
        let bodies = [true, false].map { full -> Tops in
            let model = landmark.model(full: full)
            return Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
                (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint(centre.x + $0.x, foot + $0.z, centre.z - $0.y) }
            })
        }
        var buried = -Float.infinity, hanging = -Float.infinity, bare = 0, spots = 0
        for (index, terrace) in landmark.terraces.enumerated() {
            let xs = terrace.ring.map(\.x), ys = terrace.ring.map(\.y)
            for x in stride(from: xs.min()! + 0.17, to: xs.max()!, by: 0.5) {
                for y in stride(from: ys.min()! + 0.17, to: ys.max()!, by: 0.5) where terrace.holds(x: x, y: y) {
                    spots += 1
                    let at = (x: centre.x + x, z: centre.z - y), floor = foot + terrace.floor(x: x, y: y)
                    if let top = laid.heights(at.x, at.z).max() { buried = max(buried, top - floor) }
                    let own = builder.steadyGround(x: at.x, z: at.z)
                    for (body, full) in zip(bodies, [true, false]) {
                        let heights = body.heights(at.x, at.z)
                        // The model paves it, but for a hand's breadth at
                        // some edges, under an eave or beside a stair's cheeks.
                        guard let low = heights.min(), low < floor - 1 else { bare += 1; continue }
                        if low > own { print("DECISION-1987 \(id): terrace \(index) \(full) \(low - own) m in the air at \(x) \(y)") }
                        hanging = max(hanging, low - own)
                    }
                }
            }
        }
        print("DECISION-1987 \(id): \(spots) spots, the ground \(buried) m over a paving at most, a base \(-hanging) m in it at least, \(bare) unpaved")
        XCTAssertGreaterThan(spots, 2_000, id)
        XCTAssertLessThan(buried, -0.42, "\(id): the ground, or the land laid 0.42 m over it, over a terrace")
        XCTAssertLessThan(hanging, 0, "\(id): in the air")
        XCTAssertLessThan(Float(bare), Float(spots) * 0.05, id)
    }

    /// Triangles seen from above, by the 8 m squares they reach.
    private struct Tops {
        private var cells: [SIMD2<Int32>: [[Map3DPoint]]] = [:]

        init(_ triangles: [[Map3DPoint]]) {
            for corners in triangles {
                let xs = corners.map(\.x), zs = corners.map(\.z)
                for column in Self.cell(xs.min()!)...Self.cell(xs.max()!) {
                    for row in Self.cell(zs.min()!)...Self.cell(zs.max()!) { cells[SIMD2(column, row), default: []].append(corners) }
                }
            }
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        /// The heights of every triangle over (or under) a point.
        func heights(_ x: Float, _ z: Float) -> [Float] {
            (cells[SIMD2(Self.cell(x), Self.cell(z))] ?? []).compactMap { t in
                let (a, b, c) = (t[0], t[1], t[2])
                let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
                guard abs(area) > 1e-4 else { return nil }
                let v = ((x - a.x) * (c.z - a.z) - (z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)) / area
                guard v >= 0, w >= 0, v + w <= 1 else { return nil }
                return a.y + (b.y - a.y) * v + (c.y - a.y) * w
            }
        }
    }

    /// From the studio's origin to where it is registered, in the game's
    /// own metres.
    private static func shift(_ item: Model) throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
        let to = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its terraces planned.
    private static func scene(_ item: Model, world: GameWorld, heights: HeightGrid?, water: WaterGrid?) throws -> (Map3DScene.Builder, Map3DPoint) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: heights)
        builder.state.water.grid = water
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return (builder, builder.point(x: at.x, y: at.y, height: 0))
    }

    /// How far (`x`, `y`) is from `terrace`, 0 on it.
    private static func distance(_ x: Float, _ y: Float, to terrace: Map3DLandmarkTerrace) -> Float {
        if terrace.holds(x: x, y: y) { return 0 }
        let ring = terrace.ring.map { Map3DPoint($0.x, 0, -$0.y) }
        return ring.indices.map { Map3DScene.Builder.distance(Map3DPoint(x, 0, -y), ring[$0], ring[($0 + 1) % ring.count]) }.min() ?? .infinity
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
