import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2133: the Hong Kong Railway Museum, the studio's model of the
/// whole ground of the old Tai Po Market station: as it was passed and where
/// it was surveyed; nothing the map lays over its terrace, before and after
/// the East Rail Line beside it is bought; its own outlines alone taken from
/// the map; and clear of the line's track.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DHKRailwayMuseumTests: XCTestCase {
    private static let landmark = Map3DHKRailwayMuseum.registration
    /// The studio's origin and how deep the model's bases go under it.
    private static let origin = (latitude: 22.448000, longitude: 114.164150), base: Float = 3
    /// The registered middle from that origin, metres east and north.
    private static let shift = (east: Float(-24.89), north: Float(23.80))
    /// The terrace's paving over the model's foot.
    private static let paving: Float = 7.75

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it.
    func testItStandsAsSurveyed() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(HongKongBaseMapTests.ground())))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let east = Float((to.x - from.x) / metre), north = Float(-(to.y - from.y) / metre)
        XCTAssertEqual(east, Self.shift.east, accuracy: 0.01)
        XCTAssertEqual(north, Self.shift.north, accuracy: 0.01)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "hongkong")
        for (full, triangles) in [(true, 5_524), (false, 2_200)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            func box(_ name: String, _ expected: [Float], where picked: (Map3DVertex) -> Bool) throws {
                let points = model.vertices.filter(picked).map { SIMD3($0.x + east, $0.y + north, $0.z - Self.base) }
                let found = try [points.map(\.x).min(), points.map(\.x).max(), points.map(\.y).min(), points.map(\.y).max(),
                                 points.map(\.z).min(), points.map(\.z).max()].map { try XCTUnwrap($0, name) }
                for (found, wanted) in zip(found, expected) { XCTAssertEqual(found, wanted, accuracy: 0.02, "\(name) \(full)") }
            }
            try box("the whole", [-110.80, 61.02, -61.90, 109.51, -3.00, 14.45]) { _ in true }
            // Its panes alone, all upright, are lit at night.
            XCTAssertTrue(model.vertices.allSatisfy { ($0.layer == LandmarkMesh.plain) == ($0.color != Map3DPalette.paneSky) })
        }
    }

    /// The map's ground, the land on it and its cuts, before and after the
    /// East Rail Line is bought: none of it over the terrace or anything on
    /// it, the steps to the street in the open but for the lowest, every foot
    /// in the ground, and no hole beside the model.
    func testNothingLiesOverItsTerrace() async throws {
        let ground = try HongKongBaseMapTests.ground()
        for (name, world) in [("before", nil), ("after", try await Self.bought().world)] as [(String, GameWorld?)] {
            let builder = try Self.scene(ground, world: world)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            XCTAssertEqual(builder.surveyedCorners(of: Map3DHKRailwayMuseum.ground, frame: frame).count, 13, "every corner listed is one of the grid's")
            XCTAssertEqual(builder.state.terraces.stands[Self.landmark.id], true, name)
            XCTAssertEqual(builder.state.terraces.cuts.isEmpty, world == nil, "\(name): cut only where the line keeps the world's own ground")
            XCTAssertLessThan(builder.steadyGround(x: 0, z: 0), Self.landmark.baseHeight, "\(name): one height whatever the ground at its middle")
            let foot = Self.landmark.baseHeight - Self.landmark.sink
            let laid = try Self.laid(builder, ground)
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                var floors: [[Map3DPoint]] = [], shallowest = Float.infinity
                for v in model.vertices where v.z < 0.01 { shallowest = min(shallowest, builder.steadyGround(x: v.x, z: -v.y) - foot) }
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    if t[0].nz > 0.9, t.contains(where: { $0.z < Self.paving + 2 }) { floors.append(t.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }) }
                }
                let tops = Tops(floors)
                var spots = 0, cut = 0, bare = 0, least = Float.infinity, steps = Set<Int>(), buried = Set<Int>()
                for x in stride(from: Float(-86.2), through: 86.2, by: 0.4) {
                    for y in stride(from: Float(-86.2), through: 86.2, by: 0.4) {
                        let floor = tops.heights(x, -y).max(), top = laid.heights(x, -y).max()
                        guard let floor else {
                            if top == nil { bare += 1 }
                            continue
                        }
                        spots += 1
                        guard let top else { cut += 1; continue }
                        // The steps down to the street and the landing at their foot.
                        if floor < foot + Self.paving - 0.05 {
                            let step = Int(((floor - foot) * 100).rounded())
                            steps.insert(step)
                            if floor < top { buried.insert(step) }
                        } else {
                            least = min(least, floor - top)
                        }
                    }
                }
                print("DECISION-2133 \(name) \(full ? "near" : "far"): \(spots) spots, \(cut) over the cut, the rest of the terrace \(least) m over the ground at least; steps \(steps.sorted()), under the ground \(buried.sorted()); feet \(shallowest) m in the ground at least; \(bare) spots bare")
                XCTAssertGreaterThan(spots, 20_000)
                XCTAssertGreaterThan(least, 0.05, "the ground over the terrace")
                XCTAssertGreaterThan(shallowest, 1, "a foot in the air")
                XCTAssertEqual(bare, 0, "a hole beside it")
                XCTAssertTrue(buried.allSatisfy { $0 < 400 }, "only the landing and the lowest step may be in the ground: \(buried.sorted())")
            }
        }
    }

    /// Of the buildings the five its own outlines are in the map alone are
    /// not drawn again (ways 191372999, 191373002, 191373003, 191373005 and
    /// 605895950; the other thirteen never were), its neighbours are, none
    /// of it is in one, and no street but the entrance lane reaches it.
    func testOnTheMap() throws {
        let ground = try HongKongBaseMapTests.ground()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets: [Float] = []
        for road in map.roads where road.kind != .service {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                streets.append((points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        XCTAssertGreaterThan(streets.count, 50, "Hong Kong's own base map")
        XCTAssertGreaterThan(try XCTUnwrap(streets.min()), 0.35, "a street under it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, kept = 0, inside = 0
        for building in Map3DFootprints(tiles: try HongKongBuildingsTests.tiles(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else { gone.append(SIMD2(middle.x, -middle.z)); continue }
            stays += 1
            kept += Self.landmark.keeps.filter { Self.inside($0.east, $0.north, ring) }.count
            inside += points.filter { Self.inside($0.x, $0.y, ring) }.count
        }
        print("DECISION-2133 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 250 m; the nearest street's edge \(streets.min() ?? 0) m away")
        func holds(_ x: Float, _ y: Float) -> Bool { gone.contains { hypot($0.x - x, $0.y - y) < 4 } }
        XCTAssertEqual(gone.count, 5, "its own outlines alone")
        XCTAssertTrue(holds(44.1, -70.1), "the station")
        XCTAssertTrue(holds(-0.1, -8.6), "the office")
        XCTAssertTrue(holds(4.9, -4.8), "the small house")
        XCTAssertTrue(holds(9.1, -19.2), "the small engine's shelter")
        XCTAssertEqual(kept, Self.landmark.keeps.count, "each neighbour it is told to keep")
        XCTAssertGreaterThan(stays, 100)
        XCTAssertEqual(inside, 0, "a corner of it in a neighbour")
    }

    /// The East Rail Line bought runs through the box north and east round it,
    /// not through its ``Map3DLandmarkRegistration/body``: it stands on, at
    /// the height it had, with room beside the track.
    func testItStandsBesideTheEastRailLine() async throws {
        let session = try await Self.bought(), world = session.world, snapshot = world.railwaySnapshot()
        let ground = try HongKongBaseMapTests.ground(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var builder = try Self.scene(ground, world: world)
        _ = builder.addTrack(snapshot)
        let points = Self.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }
        var nearest = Float.infinity, boxed = 0, rails: [Float] = []
        for line in builder.state.track.trackLines {
            for p in Self.dense(line.points) where abs(p.x) < 250 && abs(p.z) < 250 {
                let away = points.map { hypot($0.x - p.x, $0.y + p.z) }.min() ?? .infinity
                nearest = min(nearest, away)
                if away < 12 { rails.append(p.y) }
                if abs(p.x) < Self.landmark.size.x / 2, abs(p.z) < Self.landmark.size.y / 2 { boxed += 1 }
            }
        }
        print("DECISION-2133 the East Rail Line \(nearest) m away, its rails beside it \(rails.min() ?? 0) to \(rails.max() ?? 0) m up, \(boxed) of its points in the box round it")
        XCTAssertGreaterThan(boxed, 0, "the line no longer needs `body`")
        XCTAssertGreaterThan(nearest, 5)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(Self.landmark.id))
        XCTAssertEqual(try XCTUnwrap(builder.state.landmarks.placedGround[Self.landmark.id]), Self.landmark.baseHeight - Self.landmark.sink, accuracy: 0.001)
    }

    // MARK: -

    /// A game with the East Rail Line laid, which is sold in sections.
    private static func bought() async throws -> GameSession {
        let session = try HongKongMapTests.hongKong(demo: true)
        let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) { $0.lineKey == "hkmtr|EAL" }
        XCTAssertEqual(outcome?.lines, 1, session.message?.text ?? "")
        return session
    }

    /// `points` with more between them, at most 2 m apart.
    private static func dense(_ points: [Map3DPoint]) -> [Map3DPoint] {
        zip(points, points.dropFirst()).flatMap { a, b in
            let steps = max(1, Int(((b - a).length / 2).rounded(.up)))
            return (0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }
        }
    }

    /// The ground as the map lays it round it, its cuts, their walls and the
    /// base map's land on it.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in map.areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 160 && abs($0.z) < 160 } })
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its terraces planned.
    private static func scene(_ ground: OverseasGround, world played: GameWorld? = nil) throws -> Map3DScene.Builder {
        var world = played ?? GameWorld.newOverseasGame(ground)
        if played == nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return builder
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
