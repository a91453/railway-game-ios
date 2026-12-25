import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2059: the Former Audience Hall of the Heijo Palace site in Nara
/// and its south gate, the studio's one model of the two: as it was passed,
/// where it was surveyed, every step of its eight stairs over the ground the
/// map draws, the gate standing on its own lower ground rather than in it,
/// their own two outlines alone taken from the map and the towers either side
/// of the gate left there.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHeijoDaigokudenTests: XCTestCase {
    private static let landmark = Map3DHeijoDaigokuden.registration
    /// The studio's origin, the middle of the hall, from which it measured
    /// everything.
    private static let origin = (latitude: 34.693933, longitude: 135.794242)
    /// How far the model rises a metre north (`--slope`), and the studio's 0
    /// over the model's foot at the middle: how deep its bases go and what
    /// the slope takes the northern one lower.
    private static let slope: Float = -0.0057, base: Float = 7.5 + 0.77
    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - slope * v.y - base }

    /// Every triangle kept, and each model, the slope taken out, within two
    /// centimetres of where the studio measured it: the hall and the gate
    /// 241 m apart, the gate's stairs down to 5.28 m under the hall's, every
    /// ridge level from east to west.
    func testItStandsAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let shift = (east: Float((to.x - from.x) / metre), north: Float(-(to.y - from.y) / metre))
        XCTAssertEqual(shift.east, 0, accuracy: 0.02)
        XCTAssertEqual(shift.north, -115.84, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 4_380), (false, 1_782)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { (at: SIMD3($0.x + shift.east, $0.y + shift.north, Self.surveyed($0)), color: $0.color) }
            func expect(_ points: [SIMD3<Float>], _ expected: [Float], _ name: String) throws {
                let found = try [points.map(\.x).min(), points.map(\.x).max(), points.map(\.y).min(), points.map(\.y).max(),
                                 points.map(\.z).min(), points.map(\.z).max()].map { try XCTUnwrap($0) }
                for (found, wanted) in zip(found, expected) { XCTAssertEqual(found, wanted, accuracy: 0.03, "\(name) \(full)") }
            }
            let hall = corners.filter { $0.at.y > -100 }, gate = corners.filter { $0.at.y < -200 }
            XCTAssertEqual(hall.count + gate.count, corners.count, "nothing between the two")
            try expect(hall.map(\.at), [-30.80, 30.80, -18.85, 18.55, -7.50, 28.60], "the hall")
            try expect(gate.map(\.at), [-15.60, 15.60, -250.23, -231.81, -7.50, 15.41], "the gate")
            // The gilt ornaments at the two ends of the hall's ridge.
            let gilt = hall.filter { $0.color == Map3DPalette.slatGold && $0.at.z > 28 }.map(\.at)
            let west = gilt.filter { $0.x < -5 }.map(\.z).max(), east = gilt.filter { $0.x > 5 }.map(\.z).max()
            XCTAssertEqual(try XCTUnwrap(west), try XCTUnwrap(east), accuracy: 0.011, "a ridge out of level")
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings, neither the ground nor the park the
    /// map draws on it is over a step of the eight stairs, the lowest of each
    /// is no tall step over it, and the foot of both buildings, near and far,
    /// is well down in the ground, a metre and a half out from it too.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let models = [true, false].map { Self.landmark.model(full: $0) }
        let feet = Set(models.flatMap { $0.vertices.filter { Self.surveyed($0) < -7.48 } }.map { SIMD3($0.x, $0.y, $0.z) })
        XCTAssertGreaterThan(feet.count, 30)
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let round = stride(from: Float(-140), through: 140, by: 10).flatMap { y in [Float(-30), 0, 30].map { builder.steadyGround(x: $0, z: -y) } }
            guard seen.insert(round).inserted else { continue }
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            var least = [Float.infinity, .infinity]
            for p in feet {
                for step in 0...8 {
                    let turn = Float(step) * Float.pi / 4, out: Float = step == 8 ? 0 : 1.5
                    let x = p.x + out * cos(turn), y = p.y + out * sin(turn)
                    let floor = Self.landmark.terraces.filter { $0.holds(x: x, y: y) }.map { foot + $0.floor(x: x, y: y) - 0.24 }.min() ?? .infinity
                    let which = p.y > 0 ? 0 : 1
                    least[which] = min(least[which], min(floor, builder.steadyGround(x: x, z: -y)) - foot - p.z)
                }
            }
            print("DECISION-2059 the hall's foot \(least[0]) m in the ground at least, the gate's \(least[1]) m")
            XCTAssertGreaterThan(least[0], 5, "the hall in the air")
            XCTAssertGreaterThan(least[1], 1.5, "the gate in the air")
            let laid = try Self.laid(builder, ground)
            for (model, full) in zip(models, [true, false]) { checkStairs(model, full, laid, foot) }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// Looks down on the treads of the eight stairs, each quarter metre.
    private func checkStairs(_ model: LandmarkMesh, _ full: Bool, _ laid: Tops, _ foot: Float) {
        /// Each stair by a box round it, metres from the middle, and how many
        /// treads it has under its platform.
        let stairs: [(name: String, x: ClosedRange<Float>, y: ClosedRange<Float>, treads: Int)] = [
            ("the hall's, south", -6...6, 90...105, 12), ("the hall's, north-west", -18...(-9), 126...136, 12),
            ("the hall's, north", -5...5, 126...136, 12), ("the hall's, north-east", 9...18, 126...136, 12),
            ("the hall's, west", -32...(-23), 105...120, 12), ("the hall's, east", 23...32, 105...120, 12),
            ("the gate's, north", -8...8, -118...(-115), 3), ("the gate's, south", -8...8, -135...(-132), 4)]
        for stair in stairs {
            var levels = Set<Int>(), treads: [[Map3DPoint]] = []
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                guard t[0].color == Map3DPalette.plaza, t[0].nz > 0.9,
                      t.allSatisfy({ stair.x.contains($0.x) && stair.y.contains($0.y) }) else { continue }
                treads.append(t.map { Map3DPoint($0.x, $0.z, -$0.y) })
                levels.insert(Int((Self.surveyed(t[0]) * 20).rounded()))
            }
            let floors = Tops(treads)
            var spots = 0, open = 0, least = Float.infinity
            for x in stride(from: stair.x.lowerBound + 0.1, through: stair.x.upperBound, by: 0.25) {
                for y in stride(from: stair.y.lowerBound + 0.05, through: stair.y.upperBound, by: 0.125) {
                    guard let floor = floors.heights(x, -y).max() else { continue }
                    spots += 1
                    guard let top = laid.heights(x, -y).max() else { open += 1; continue }
                    least = min(least, foot + floor - top)
                }
            }
            print("DECISION-2059 \(stair.name) (\(full ? "near" : "far")): \(levels.count) treads, \(spots) spots, \(open) over a cut, else \(least) m over the ground at least")
            XCTAssertEqual(levels.count, stair.treads, stair.name)
            XCTAssertGreaterThan(spots, 50, stair.name)
            XCTAssertGreaterThan(least, 0.02, "the ground over \(stair.name)")
            if open == 0 { XCTAssertLessThan(least, 0.8, "\(stair.name) up in the air") }
        }
    }

    /// No street runs near it; of the buildings, its own two outlines alone
    /// (ways 105145325 and 1423223776) are not drawn again, and the towers
    /// either side of the gate (ways 1423223774 and 1499247887), 4 to 6 m
    /// from its steps and eaves, are.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0, street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2) + Map3DScene.Builder.sidewalk(of: road.kind)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                streets += 1
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2059 the nearest street's edge \(street) m away of \(streets)")
        XCTAssertGreaterThan(streets, 5, "Nara's own base map")
        XCTAssertGreaterThan(street, 10, "a street by it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [SIMD2<Float>] = [], neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 320 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays.append(SIMD2(middle.x, -middle.z))
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2059 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays.count) drawn within 320 m, the nearest \(neighbour) m away")
        func holds(_ list: [SIMD2<Float>], _ x: Float, _ y: Float) -> Bool { list.contains { hypot($0.x - x, $0.y - y) < 3 } }
        XCTAssertEqual(gone.count, 2, "its own outlines alone")
        XCTAssertTrue(holds(gone, 0, 115.7), "the hall")
        XCTAssertTrue(holds(gone, 0, -125.3), "the gate")
        XCTAssertTrue(holds(stays, 40.8, -122.3), "the east tower")
        XCTAssertTrue(holds(stays, -42.5, -125.3), "the west tower")
        XCTAssertGreaterThan(neighbour, 3)
    }

    // MARK: -

    /// The ground as the map lays it round the two, its terrace cut, and the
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
        }.filter { $0.contains { abs($0.x) < 60 && abs($0.z) < 170 } })
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its terraces planned.
    private static func scene(_ ground: OverseasGround, start: Int) throws -> Map3DScene.Builder {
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
        builder.levelGround(under: snapshot)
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
