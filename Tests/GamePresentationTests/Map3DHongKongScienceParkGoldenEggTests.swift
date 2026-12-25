import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2146: the "Golden Egg" of Hong Kong's Science Park, the studio's
/// model: where it was surveyed; its steps and its pool over everything the
/// map lays there and its foot in the ground; its own outline alone taken
/// from the map, the tower beside it over no more than the end of its roof.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHongKongScienceParkGoldenEggTests: XCTestCase {
    private static let landmark = Map3DHongKongScienceParkGoldenEgg.registration
    /// The studio's origin, and its 0 over the model's foot.
    private static let origin = (latitude: 22.426512, longitude: 114.211241), base: Float = 2
    /// The registered middle from that origin, metres east and north.
    private static let shift = (east: Float(-4.55), north: Float(4.20))
    /// The colours of the shell.
    private static let gold = [Map3DPalette.slatGold, Map3DPalette.playerRoof]

    /// Every triangle kept, near and far within two centimetres of where the
    /// studio measured them, the shell clear of the foyer under it, and the
    /// foyer's upright panes alone lit at night.
    func testItStandsAsSurveyed() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(HongKongMapTests.ground())))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let east = Float((to.x - from.x) / metre), north = Float(-(to.y - from.y) / metre)
        XCTAssertEqual(east, Self.shift.east, accuracy: 0.01)
        XCTAssertEqual(north, Self.shift.north, accuracy: 0.01)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.hongKong.packFolder)
        for (full, triangles) in [(true, 4_480), (false, 1_892)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let points = model.vertices.map { SIMD3($0.x + east, $0.y + north, $0.z - Self.base) }
            for (found, wanted) in try [(points.map(\.x).min(), Float(-36.91)), (points.map(\.x).max(), 27.81),
                                        (points.map(\.y).min(), -29.82), (points.map(\.y).max(), 38.22),
                                        (points.map(\.z).min(), -2.00), (points.map(\.z).max(), 23.95)].map({ try (XCTUnwrap($0.0), $0.1) }) {
                XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)")
            }
            let shell = model.vertices.filter { Self.gold.contains($0.color) }.map { $0.z - Self.base }
            XCTAssertGreaterThan(try XCTUnwrap(shell.min()), 5.4, "the shell on the ground: \(full)")
            let panes = model.vertices.filter { $0.color == Map3DPalette.paneSky }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { abs($0.nz) < 0.02 }, "a pane that is not upright: \(full)")
            XCTAssertTrue(model.vertices.allSatisfy { ($0.layer == LandmarkMesh.plain) == ($0.color != Map3DPalette.paneSky) })
        }
    }

    /// The map's ground, its cover and its lake: none of it over a step, the
    /// plaza or the pool, and every foot of the model in the ground.
    func testNothingLiesOverItsPlaza() throws {
        let ground = try HongKongMapTests.ground()
        let builder = try Self.scene(ground)
        let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
        let laid = try Self.laid(builder, ground)
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            let shallowest = try XCTUnwrap(model.vertices.filter { $0.z < 0.011 }.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot }.min())
            let floors = Tops(Self.triangles(of: model) { $0.allSatisfy { $0.nz > 0.9 && $0.z < Self.base + 1 } }.map { $0.map { Map3DPoint($0.x, foot + $0.z, -$0.y) } })
            var spots = 0, least = Float.infinity, most: Float = 0
            for x in stride(from: Float(-34), through: 34, by: 0.4) {
                for y in stride(from: Float(-36), through: 36, by: 0.4) {
                    guard let floor = floors.heights(x, -y).max(), let top = laid.heights(x, -y).max() else { continue }
                    spots += 1
                    least = min(least, floor - top)
                    most = max(most, floor - top)
                }
            }
            print("DECISION-2146 \(full ? "near" : "far"): \(spots) spots, its floors \(least) to \(most) m over the map, its feet at least \(shallowest) m in the ground")
            XCTAssertGreaterThan(spots, 10_000)
            XCTAssertGreaterThan(least, 0.1, "the map over its floor")
            XCTAssertLessThan(most, 1.2, "its plaza in the air")
            XCTAssertGreaterThan(shallowest, 1.5, "a foot in the air")
        }
    }

    /// Of the buildings its own outline alone is not drawn again. The two
    /// round it stay: the Lands Department's outline of the tower south-east
    /// of it, drawn from the ground up, holds the last metre of the foyer's
    /// roof, and nothing of the shell.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground()
        var builder = try Self.scene(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let model = Self.landmark.model(full: true), points = Set(model.vertices.map { SIMD2($0.x, $0.y) })
        let plan = Tops(Self.triangles(of: model) { _ in true }.map { $0.map { Map3DPoint($0.x, $0.z, -$0.y) } })
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.count(builder)
        let footprints = try FootprintTiles(data: Data(contentsOf: try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile), options: .alwaysMapped), cities: [])
        var gone: [SIMD2<Float>] = [], stays = 0, overlaps: [Float] = [], highest: Float = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard ring.contains(where: { hypot($0.x, $0.z) < 100 }) else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.count(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            var inside = 0
            for x in stride(from: Float(-32.2), through: 32.2, by: 0.2) {
                for y in stride(from: Float(-34), through: 34, by: 0.2) where Self.inside(x, y, ring) {
                    guard let top = plan.heights(x, -y).max() else { continue }
                    inside += 1
                    highest = max(highest, top - Self.base)
                }
            }
            if inside > 0 { overlaps.append(Float(inside) * 0.04) }
        }
        print("DECISION-2146 the nearest street's edge \(street) m away; not drawn \(gone); \(stays) drawn near it, over \(overlaps) m² of it, up to \(highest) m")
        XCTAssertGreaterThan(street, 5, "a street under it")
        XCTAssertEqual(gone.count, 1, "a neighbour taken")
        XCTAssertLessThan(hypot((gone.first ?? .zero).x + 4.5, (gone.first ?? .zero).y + 8), 4, "its own outline drawn in it")
        XCTAssertGreaterThanOrEqual(stays, 5)
        XCTAssertEqual(overlaps.count, 2, "the tower south-east of it and its podium alone")
        XCTAssertLessThan(overlaps.max() ?? 0, 20)
        XCTAssertLessThan(highest, 5.6, "a neighbour in the shell")
    }

    // MARK: -

    /// The scene round it, its middle at the scene's, on the ground as the
    /// map draws it.
    private static func scene(_ ground: OverseasGround) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground)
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
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return builder
    }

    /// The ground as the map lays it round it, with the base map's cover and
    /// its lake.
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
        }.filter { $0.contains { abs($0.x) < 100 && abs($0.z) < 100 } })
    }

    private static func triangles(of model: LandmarkMesh, where picked: ([Map3DVertex]) -> Bool) -> [[Map3DVertex]] {
        stride(from: 0, to: model.indices.count - 2, by: 3).map { at in (0..<3).map { model.vertices[Int(model.indices[at + $0])] } }.filter(picked)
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

    private static func count(_ builder: Map3DScene.Builder) -> Int {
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
