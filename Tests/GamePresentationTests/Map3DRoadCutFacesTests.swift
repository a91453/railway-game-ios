import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2360 (HK-ROAD-CUTS): where a road's cutting is narrowed beside a
/// building, meets another road's or ends in the hillside, no wall stood and
/// one looked in under the ground. A face closes it there now, and none is
/// laid where the road's own wall stands.
final class Map3DRoadCutFacesTests: XCTestCase {
    private typealias Point = Map3DBaseMap.Point

    /// A world 1,024 m square, level at 20 m, or with a ridge of `ridge`
    /// metres across it at z 512.
    private func world(ridge: Int = 20) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        let heights = (0..<(side * side)).map { Int16($0 / side == 8 ? ridge : 20) }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        return world
    }

    /// A cutting `depth` metres deep and 10 m wide along x 500, 40 m long
    /// from z `start`, and nothing but its faces.
    private func cutting(depth: Float, from start: Float = 100, region: WorldRegion? = nil) throws -> Map3DScene.Builder {
        let flat = try world()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: region ?? WorldRegion(bounds: flat.bounds), world: flat)
        let rail = 20 - depth + Map3DScene.Builder.bedDrop + Map3DTrenches.floorDrop
        let sections = stride(from: start, through: start + 40, by: 2).map {
            Map3DTrenches.Section(rail: Map3DPoint(500, rail, $0), across: Map3DPoint(1, 0, 0), floor: (5, 5), rim: (5, 5))
        }
        builder.state.roadBed.cuts = Map3DTrenches(runs: [], portalEnds: [], bores: [sections])
        builder.addRoadCutFaces()
        return builder
    }

    private func triangles(_ builder: Map3DScene.Builder) -> [[Map3DVertex]] {
        (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }
    }

    /// The upright ones: a face, not its coping.
    private func faces(_ triangles: [[Map3DVertex]]) -> [[Map3DVertex]] { triangles.filter { abs($0[0].ny) < 0.01 } }

    /// The triangles by the 8 m squares they touch, and whether a segment
    /// crosses one.
    private struct Solid {
        private let triangles: [[Map3DPoint]]
        private var cells: [Map3DScene.ChunkKey: [Int]] = [:]

        private static func squares(_ points: [Map3DPoint]) -> [Map3DScene.ChunkKey] {
            func key(_ value: Float) -> Int { Int((value / 8).rounded(.down)) }
            let xs = points.map(\.x), zs = points.map(\.z)
            return (key(zs.min()!)...key(zs.max()!)).flatMap { row in
                (key(xs.min()!)...key(xs.max()!)).map { Map3DScene.ChunkKey(column: $0, row: row) }
            }
        }

        init(_ drawn: [[Map3DVertex]]) {
            triangles = drawn.map { $0.map { Map3DPoint($0.x, $0.y, $0.z) } }
            for (index, triangle) in triangles.enumerated() {
                for square in Self.squares(triangle) { cells[square, default: []].append(index) }
            }
        }

        func stands(between a: Map3DPoint, and b: Map3DPoint) -> Bool {
            let way = b - a
            return Self.squares([a, b]).contains { square in
                (cells[square] ?? []).contains { index in
                    let t = triangles[index], one = t[1] - t[0], two = t[2] - t[0]
                    let h = way.cross(two), det = one.dot(h)
                    guard abs(det) > 1e-7 else { return false }
                    let s = a - t[0], u = s.dot(h) / det, q = s.cross(one), v = way.dot(q) / det
                    guard u >= -1e-3, u <= 1.001, v >= -1e-3, u + v <= 1.001 else { return false }
                    return (0...1).contains(two.dot(q) / det)
                }
            }
        }
    }

    /// Both sides and both ends of a cutting with no road's wall are closed
    /// from under its bed to over the ground, looking into it; between its
    /// pieces nothing stands.
    func testACuttingNoWallStandsAlongIsClosedAllRound() throws {
        let drawn = triangles(try cutting(depth: 3)), solid = Solid(drawn)
        XCTAssertFalse(drawn.isEmpty)
        let inside = Map3DPoint(500, 0, 120)
        for height: Float in [17.1, 18.5, 19.9] {
            for z in stride(from: Float(101), to: 140, by: 1.5) {
                for x: Float in [494, 506] {
                    XCTAssertTrue(solid.stands(between: .init(500, height, z), and: .init(x, height, z)), "open towards x \(x) at z \(z), \(height) m")
                }
            }
            for x in stride(from: Float(495.5), to: 505, by: 1.5) {
                for z: Float in [99, 141] {
                    XCTAssertTrue(solid.stands(between: .init(x, height, 120), and: .init(x, height, z)), "open towards z \(z) at x \(x), \(height) m")
                }
            }
            XCTAssertFalse(solid.stands(between: .init(500, height, 100.5), and: .init(500, height, 139.5)), "nothing across the road")
        }
        for face in faces(drawn) {
            let v = face[0]
            XCTAssertGreaterThan(v.nx * (inside.x - v.x) + v.nz * (inside.z - v.z), 0, "a face is seen from the road")
            XCTAssertLessThan(face.map(\.y).min()!, 17)
            XCTAssertGreaterThan(face.map(\.y).max()!, 16.8)
        }
        // Its coping reaches less far than a cutting keeps from a building.
        XCTAssertTrue(drawn.joined().allSatisfy { (494.84...505.16).contains($0.x) && (99.84...140.16).contains($0.z) })
    }

    /// A road's kerb is no cutting.
    func testAShallowCuttingHasNoFaces() throws {
        XCTAssertTrue(try triangles(cutting(depth: 0.1)).isEmpty)
    }

    /// A cutting over the line between two chunks, each built on its own:
    /// each has the faces the whole has there, though one piece of the
    /// cutting lies mostly in the other.
    func testAChunksFacesAreThoseOfTheWhole() throws {
        let metre = Map3DScene.Builder.metre, side = Double(Map3DScene.chunkSize)
        let whole = try cutting(depth: 3, from: Float(side) - 19.5)
        XCTAssertEqual(whole.meshes.count, 2)
        for (key, mesh) in whole.meshes {
            let z = Double(key.row) * side
            let part = try cutting(depth: 3, from: Float(side) - 19.5, region: WorldRegion(minX: 0, minY: z * metre, maxX: side * metre, maxY: (z + side) * metre))
            XCTAssertEqual(part.meshes.count, 1)
            let chunk = try XCTUnwrap(part.meshes[key])
            XCTAssertEqual(chunk.indices, mesh.indices)
            XCTAssertTrue(chunk.vertices.withUnsafeBytes { bytes in mesh.vertices.withUnsafeBytes { bytes.elementsEqual($0) } }, "\(key)")
        }
    }

    /// A road over a ridge, its cutting narrowed beside a building 3.5 m from
    /// its middle: a face stands there, short of the building, and the other
    /// side, where the road's own wall stands, has no second one.
    func testACuttingNarrowedByABuildingIsClosedShortOfIt() throws {
        let ridge = try world(ridge: 35), metre = Map3DScene.Builder.metre
        let road = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [.init(x: 500, z: 100), .init(x: 500, z: 900)],
                                     bounds: .init(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024))
        let map = Map3DBaseMap(roads: [road])
        let footprint: [(x: Double, y: Double)] = [(503.5, 495), (515, 495), (515, 530), (503.5, 530)].map { ($0.0 * metre, $0.1 * metre) }
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: ridge.bounds), world: ridge)
        builder.trackCover = Map3DTrackCover(ridge.railwaySnapshot(), builder: &builder)
        builder.prepareRoadCutBuildings([Map3DFootprints.Building(storeys: 3, storeysFrom: .landsd, use: 0, rings: [footprint])])
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        let bed = try XCTUnwrap(builder.state.roadBed.level(at: .init(x: 500, z: 512), along: (0, 1), onDeck: false))
        XCTAssertGreaterThan(builder.drawnGround(x: 500, z: 512) - bed, 1, "a cutting to close")
        let height = (builder.drawnGround(x: 500, z: 512) + bed) / 2 + 0.1
        let road512 = Map3DPoint(501, height, 512), building = Map3DPoint(503.6, height, 512)
        XCTAssertFalse(Solid(triangles(builder)).stands(between: road512, and: building), "open before")

        builder.meshes = [:]
        builder.nearMeshes = [:]
        builder.addRoadCutFaces()
        let added = triangles(builder)
        XCTAssertTrue(Solid(added).stands(between: road512, and: building), "closed after")
        XCTAssertTrue(added.joined().allSatisfy { !($0.x > 503.5 && $0.x < 515 && $0.z > 495 && $0.z < 530) }, "none in the building")
        XCTAssertFalse(Solid(added).stands(between: road512, and: .init(480, height, 512)), "the road's own wall stands on the other side")
    }

    /// Hong Kong's Mid-Levels, 500 m square, from the roads' own middle
    /// lines: every 2 m to each side, where the ground rises over the road
    /// something stands at half that height. Counted by what is open, its
    /// length by its height: 31 % before, 1 % now.
    func testTheMidLevelsCuttingsAreClosed() throws {
        let ground = try HongKongMapTests.ground(), heights = try XCTUnwrap(ground.heights), half = 250.0
        var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Map3DScene.Builder.metre
        let at = frame.worldPosition(latitude: 22.2798, longitude: 114.1510)
        func box(_ reach: Double) -> WorldRegion {
            WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
        }
        let map = Map3DBaseMap(tiles: try HongKongBaseMapTests.tiles(), frame: frame, region: box(half), originX: at.x, originY: at.y)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: box(half), world: world, heights: heights)
        builder.state.streets.levels = Map3DStreetLevels(grid: try XCTUnwrap(heights.streetLevels), frame: frame, originX: at.x, originY: at.y)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        let buildings = try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile)
        let tiles = try FootprintTiles(data: Data(contentsOf: buildings, options: .alwaysMapped), cities: [])
        builder.prepareRoadCutBuildings(Map3DFootprints(tiles: tiles, frame: frame, region: box(half + 250)).buildings)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)

        // Where a road's side is cut into the ground, and what lies half way up.
        var edges: [(near: Map3DPoint, far: Map3DPoint, over: Double)] = []
        for road in map.roads where road.bridgeLevel == 0 && road.kind != .motorway && road.points.count >= 2 {
            let reach = Map3DRoadBed.half(road.kind, ramp: road.isRamp) + 1
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let length = hypot(b.x - a.x, b.z - a.z)
                guard length > 0.01 else { continue }
                let way = (x: (b.x - a.x) / length, z: (b.z - a.z) / length)
                for metres in stride(from: 1.0, to: length, by: 2) {
                    let p = Point(x: a.x + way.x * metres, z: a.z + way.z * metres), raised = builder.roadRise(at: p, along: way, onDeck: false)
                    guard abs(p.x) < half - 20, abs(p.z) < half - 20, !raised.onBridge, abs(raised.rise) < 0.01,
                          let bed = builder.state.roadBed.level(at: p, along: way, onDeck: false) else { continue }
                    let top = bed + Map3DScene.Builder.sidewalkLift
                    for side in [1.0, -1.0] {
                        func out(_ u: Double) -> Point { Point(x: p.x + way.z * side * u, z: p.z - way.x * side * u) }
                        guard let edge = stride(from: 0.0, through: reach, by: 0.1).first(where: { u in
                            builder.cutting(at: out(u)) == nil && builder.drawnGround(x: Float(out(u).x), z: Float(out(u).z)) > top + 0.3
                        }), edge > 0.05 else { continue }
                        let over = builder.drawnGround(x: Float(out(edge).x), z: Float(out(edge).z)) - top
                        let near = out(max(0, edge - 0.35)), far = out(edge + 0.25)
                        edges.append((.init(Float(near.x), top + over / 2, Float(near.z)), .init(Float(far.x), top + over / 2, Float(far.z)), Double(over)))
                    }
                }
            }
        }
        func open() -> Double {
            let solid = Solid(triangles(builder))
            return edges.filter { !solid.stands(between: $0.near, and: $0.far) }.map(\.over).reduce(0, +) / edges.map(\.over).reduce(0, +)
        }
        let before = open()
        builder.addRoadCutFaces()
        let after = open()
        XCTAssertGreaterThan(edges.count, 500)
        XCTAssertGreaterThan(before, 0.1)
        XCTAssertLessThan(after, 0.03)
    }
}
