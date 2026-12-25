import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2031: Wakayama Castle's keep and the ring of turrets, galleries
/// and gate round its court, the studio's model: as it was passed, over the
/// very ground it was surveyed on; on a hilltop made level, no wall in the
/// air, no paving under the ground and the ramp to its gate starting on it;
/// the streets clear of it and the real buildings round it left as they were.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DWakayamaCastleTests: XCTestCase {
    private static let landmark = Map3DWakayamaCastle.registration
    /// The studio's origin, the middle of the ring, from which it measured
    /// everything, and its datum over the model's foot.
    private static let origin = (latitude: 34.227573, longitude: 135.171196)
    private static let datum: Float = 13

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the great and the small keep, the
    /// north-western turret and the gate. It is registered at the middle of
    /// its footprint and stands where it would at the studio's origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 4_796), (false, 1_892)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -51.09, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 48.69, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -31.65, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 32.36, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 29.61, accuracy: 0.011, "the great keep's dolphins")
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -13, accuracy: 0.011, "the walls' foot, 7 m deeper")
            func top(_ x: ClosedRange<Float>, _ y: ClosedRange<Float>) -> Float? {
                corners.filter { x.contains($0.x) && y.contains($0.y) }.map(\.z).max()
            }
            // The small keep's ridge, the north-western turret's and the
            // Kusunoki Gate's (the far model leaves the turret's fishes out).
            XCTAssertEqual(try XCTUnwrap(top(10...35, 14...33)), full ? 19.48 : 19.44, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(top(-49 ... -34, -9 ... 7)), full ? 15.32 : 14.44, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(top(-15 ... 1, -24 ... -12)), full ? 14.28 : 13.54, accuracy: 0.011)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings the hilltop is one level, the world's
    /// own at its middle; every wall goes down into the ground, near and
    /// far; nothing the map lays as ground is over its court, its gate or
    /// its ramp, whose foot is on it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            for x in stride(from: Float(-49.89), through: 49.89, by: 4.989) {
                for y in stride(from: Float(-32), through: 22, by: 4.5) {
                    XCTAssertEqual(builder.steadyGround(x: x, z: -y), 38, accuracy: 0.001)
                }
            }
            guard start == 0 else { continue }
            checkFeet(builder, least: 5)
            checkPaving(builder)
            // Track in the hill keeps its cells as the world has them: the
            // walls reach that ground too, levelled or not.
            checkFeet(try Self.scene(ground, start: start, site: false), least: 0.3)
            checkFeet(try Self.scene(ground, start: start, levelled: false, site: false), least: 0.3)
        }
    }

    /// The lowest corners of each part standing in the ground, not over it.
    private func checkFeet(_ builder: Map3DScene.Builder, least: Float) {
        let foot = Self.foot(builder)
        for full in [true, false] {
            let feet = Self.feet(Self.landmark.model(full: full))
            var found = Float.infinity
            for part in feet {
                let under = part.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot - $0.z }.min() ?? 0
                found = min(found, under)
                XCTAssertGreaterThan(under, least, "a wall in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2031 \(full ? "near" : "far"): \(feet.count) feet, \(found) m in the ground at least")
            XCTAssertGreaterThanOrEqual(feet.count, 1)
        }
    }

    /// Looks down on it each half metre: what lies level or slopes gently is
    /// over the ground and the wood laid 0.18 m over that.
    private func checkPaving(_ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder), wood = Map3DScene.Builder.lift(of: .wood)
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            var level: [[Map3DPoint]] = []
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let corners = (0..<3).map { (k: Int) -> Map3DPoint in
                    let v = model.vertices[Int(model.indices[at + k])]
                    return Map3DPoint(v.x, foot + v.z, -v.y)
                }
                let up = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized?.y ?? 0
                if up > 0.8 { level.append(corners) }
            }
            let tops = Tops(level)
            var least = Float.infinity, spots = 0
            for x in stride(from: Float(-49.7), through: 49.7, by: 0.5) {
                for y in stride(from: Float(-31.8), through: 31.8, by: 0.5) {
                    guard let top = tops.heights(x, -y).max() else { continue }
                    spots += 1
                    least = min(least, top - builder.steadyGround(x: x, z: -y))
                }
            }
            print("DECISION-2031 \(full ? "near" : "far"): \(spots) spots, the lowest \(least) m over the ground")
            XCTAssertGreaterThan(spots, 10_000)
            XCTAssertGreaterThan(least, wood + 0.05, "paving under the wood")
            XCTAssertLessThan(least, 0.5, "the ramp starts in the air")
        }
    }

    /// The streets run past it and none through it; its own outlines are not
    /// drawn again and nothing else is taken from beside it.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let near = Self.landmark.model(full: true), id = Self.landmark.id
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let points = Set([near, Self.landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
        var streets: [String: Float] = [:]
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                let clear = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                streets["\(road.kind)"] = min(streets["\(road.kind)"] ?? .infinity, clear - half)
            }
        }
        print("DECISION-2031 the nearest streets' edges: \(streets)")
        XCTAssertGreaterThan(try XCTUnwrap(streets.values.min()), 0, "a street through it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 200 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2031 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThanOrEqual(stays, 3)
        XCTAssertGreaterThan(neighbour, 0.3)
        // The ten of the ring go (ways 363851295, 363851296, 449834000,
        // 475423307, 449833995, 475423306, 363851297, 449833990, 363851292
        // and 449833997), and nothing beside it.
        XCTAssertEqual(gone.count, 10)
        XCTAssertTrue(gone.allSatisfy { abs($0.x) < 49.89 && abs($0.y) < 32 })
    }

    // MARK: -

    /// The model's foot over the map's datum.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it; without the level hilltop (`site`), or as the world has it
    /// (`levelled`), to measure those.
    private static func scene(_ ground: OverseasGround, start: Int, levelled: Bool = true, site: Bool = true) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        if levelled { builder.levelGround(under: snapshot) }
        if site { builder.fixLevelledSites(frame: frame, under: snapshot) }
        return builder
    }

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The lowest corners of each separate building or wall: the parts
    /// of the model joined by where their boxes meet, those of a part that
    /// stands on another left out.
    private static func feet(_ model: LandmarkMesh) -> [[SIMD3<Float>]] {
        var parent = Array(model.vertices.indices), first: [SIMD3<Int32>: Int] = [:]
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for (index, v) in model.vertices.enumerated() {
            let key = SIMD3(Int32((v.x * 100).rounded()), Int32((v.y * 100).rounded()), Int32((v.z * 100).rounded()))
            if let other = first[key] { parent[root(index)] = root(other) } else { first[key] = index }
        }
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = root(Int(model.indices[at]))
            for k in 1...2 { parent[root(Int(model.indices[at + k]))] = a }
        }
        var parts: [Int: [SIMD3<Float>]] = [:]
        for (index, v) in model.vertices.enumerated() { parts[root(index), default: []].append(SIMD3(v.x, v.y, v.z)) }
        struct Box { var low: SIMD3<Float>, high: SIMD3<Float>, feet: [SIMD3<Float>] }
        let boxes = parts.values.map { corners in
            let low = corners.reduce(corners[0]) { pointwiseMin($0, $1) }, high = corners.reduce(corners[0]) { pointwiseMax($0, $1) }
            return Box(low: low, high: high, feet: corners.filter { $0.z < low.z + 0.05 })
        }
        // A part that stands on no lower one.
        return boxes.enumerated().filter { index, box in
            !boxes.enumerated().contains { other, b in
                other != index && b.low.z < box.low.z - 0.001 && b.high.z >= box.low.z - 0.05
                    && b.low.x < box.high.x && b.high.x > box.low.x && b.low.y < box.high.y && b.high.y > box.low.y
            }
        }.map(\.element.feet)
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
