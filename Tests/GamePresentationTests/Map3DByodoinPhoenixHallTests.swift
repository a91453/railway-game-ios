import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2022: the Phoenix Hall of Byodoin in Uji, the studio's model on
/// its island in the Ajiike pond: where it was surveyed; its island and the
/// pond on one level, the water meeting the island's shingle and neither it
/// nor the ground over the white sand; the roads clear of it and the real
/// buildings round it left as they were.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DByodoinPhoenixHallTests: XCTestCase {
    private static let landmark = Map3DByodoinPhoenixHall.registration
    /// The studio's origin, the middle of the hall's outline, from which it
    /// measured everything, and the white sand there over the model's foot.
    private static let origin = (latitude: 34.8892822, longitude: 135.8076505)
    private static let sand: Float = 2

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, both phoenixes and the two corner
    /// towers' finials. It is registered at the middle of its footprint,
    /// 7.5 m from the studio's origin, and stands where it would at that
    /// origin.
    func testItStandsAsSurveyed() throws {
        let ground = try Self.ground(), frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground)))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let shift = (east: Float((to.x - from.x) / metre), north: Float(-(to.y - from.y) / metre))
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles, east, top) in [(true, 4_796, Float(21.38), Float(15.06)), (false, 1_886, 21.19, 15.08)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.sand) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -25.71, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), east, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -25.16, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 39.49, accuracy: 0.02)
            func height(_ y: ClosedRange<Float>) -> Float? { corners.filter { y.contains($0.y) }.map(\.z).max() }
            for side in [Float(-1), 1] {
                let middle = side * 5
                XCTAssertEqual(try XCTUnwrap(height(middle - 3 ... middle + 3)), top, accuracy: 0.011, "a phoenix")
                XCTAssertEqual(try XCTUnwrap(height(side < 0 ? -26 ... -16 : 16 ... 26)), 11.29, accuracy: 0.011, "a corner tower")
            }
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings the ground under the island and its
    /// pond is level; the water lies on it at the shingle's lower edge,
    /// all round the island and under its two bridges; and neither ground,
    /// cover nor water is over the white sand.
    func testTheIslandStandsInItsPond() throws {
        let ground = try Self.ground()
        for start in ground.layout.starts.indices {
            var (builder, map) = try Self.scene(ground, start: start)
            for east in stride(from: Float(-60), through: 60, by: 20) {
                for north in stride(from: Float(-50), through: 60, by: 10) {
                    XCTAssertEqual(builder.drawnGround(x: east, z: -north), 16, accuracy: 0.001, "\(east) \(north)")
                }
            }
            // The river's side as the map had it: no step down to its street.
            XCTAssertEqual(builder.drawnGround(x: 120, z: -40), 16, accuracy: 0.001)
            guard start == 0 else { continue }

            builder.target = .near
            builder.addGround(water: false)
            _ = builder.addBaseMap(map)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            let laid = Tops(builder.nearMeshes.values.flatMap { mesh in
                stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] } }
            }.filter { $0.contains { abs($0.x) < 80 && abs($0.z) < 80 } })
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                let body = Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
                    (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { v in
                        var v = v
                        (v.y, v.z) = (foot + v.z, -v.y)
                        return v
                    }
                })
                // Every half metre of the island, from its sand's height down.
                var on = 0, covered = 0, most = -Float.infinity, rim = 0, dry = 0
                for x in stride(from: Float(-23.4), to: 23.5, by: 0.5) {
                    for north in stride(from: Float(-32.2), to: 32.3, by: 0.5) {
                        let own = body.heights(x, -north).map(\.y), tops = laid.heights(x, -north)
                        let water = tops.filter { $0.layer == Map3DVertex.water }.map(\.y).max()
                        let land = tops.map(\.y).max() ?? -.infinity
                        if let water { XCTAssertEqual(water - foot - Self.sand, -0.455, accuracy: 0.001, "the pond is level") }
                        guard let floor = own.filter({ $0 < foot + Self.sand + 0.2 && $0 > foot + 1 }).max() else { continue }
                        on += 1
                        // The sand itself, not the shingle sloping down round it.
                        if floor > foot + Self.sand - 0.01 {
                            most = max(most, land - floor)
                            if land > floor { covered += 1 }
                        }
                        // The shingle's edge: no model beside it, east of the
                        // tail corridor's bank. Water beside it.
                        guard x > -12 else { continue }
                        for (dx, dy) in [(Float(0.5), Float(0)), (-0.5, 0), (0, 0.5), (0, -0.5)] where body.heights(x + dx, -(north + dy)).isEmpty {
                            rim += 1
                            if !(1...3).contains(where: { step in
                                laid.heights(x + dx * Float(step), -(north + dy * Float(step))).contains { $0.layer == Map3DVertex.water }
                            }) { dry += 1 }
                            break
                        }
                    }
                }
                print("DECISION-2022 \(full ? "near" : "far"): \(on) spots on the island, the map's ground \(-most) m under its sand at least, \(rim) on its edge, \(dry) of them with no water beside")
                XCTAssertGreaterThan(on, 2_000)
                XCTAssertEqual(covered, 0, "ground or water over the white sand")
                XCTAssertLessThan(most, -0.4)
                XCTAssertGreaterThan(rim, 150)
                XCTAssertEqual(dry, 0, "the water stops short of the island")
            }
        }
    }

    /// Two regions built apart, and the scene's ground kept for what moves,
    /// lay the same level.
    func testRegionsBuiltApartAgree() throws {
        let ground = try Self.ground()
        var (whole, _) = try Self.scene(ground, start: 0), (part, _) = try Self.scene(ground, start: 0, half: 150)
        let grid = whole.groundGrid()
        for east in stride(from: Float(-140), through: 140, by: 20) {
            for north in stride(from: Float(-140), through: 140, by: 20) {
                let height = whole.drawnGround(x: east, z: -north)
                XCTAssertEqual(part.drawnGround(x: east, z: -north), height, accuracy: 0.001)
                XCTAssertEqual(grid.height(x: east, z: -north, world: whole.world), height, accuracy: 0.001)
            }
        }
    }

    /// The map draws no path of its own over the model's bridge or islet
    /// (its tiles hold no footways), no road comes near, and of the real
    /// buildings only the hall's own outline is not drawn again.
    func testOnTheMap() throws {
        let ground = try Self.ground()
        let (builder, map) = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
        var nearest = Float.infinity
        for road in map.roads {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                let clear = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                nearest = min(nearest, clear - Float(road.kind.width(ramp: road.isRamp) / 2))
            }
        }
        print("DECISION-2022 the nearest road's edge \(nearest) m away")
        XCTAssertGreaterThan(nearest, 20)
        XCTAssertNil(Map3DBaseMap.roadKind("path"))

        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var stood = builder
        XCTAssertTrue(stood.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        stood.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(stood)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 200 else { continue }
            var alone = stood
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2022 not drawn: \(gone); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 1, "the hall's own outline")
        XCTAssertLessThan(gone.map { hypot($0.x, $0.y) }.max() ?? .infinity, 15)
        XCTAssertGreaterThan(stays, 150)
        XCTAssertGreaterThan(neighbour, 10)
    }

    // MARK: -

    private static func ground() throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
    }

    /// The scene round it, its middle at the scene's, its ground levelled
    /// as a scene's is, and the base map there.
    private static func scene(_ ground: OverseasGround, start: Int, half: Double = 400) throws -> (Map3DScene.Builder, Map3DBaseMap) {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let reach = half * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        return (builder, map.runningLakes(under: builder.levelledSiteIslands(frame: frame)))
    }

    /// Triangles seen from above, by the 8 m squares they reach.
    private struct Tops {
        private var cells: [SIMD2<Int32>: [[Map3DVertex]]] = [:]

        init(_ triangles: [[Map3DVertex]]) {
            for corners in triangles {
                let xs = corners.map(\.x), zs = corners.map(\.z)
                for column in Self.cell(xs.min()!)...Self.cell(xs.max()!) {
                    for row in Self.cell(zs.min()!)...Self.cell(zs.max()!) { cells[SIMD2(column, row), default: []].append(corners) }
                }
            }
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        /// The height and the layer of every triangle over (or under) a point.
        func heights(_ x: Float, _ z: Float) -> [(y: Float, layer: Float)] {
            (cells[SIMD2(Self.cell(x), Self.cell(z))] ?? []).compactMap { t in
                let (a, b, c) = (t[0], t[1], t[2])
                let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
                guard abs(area) > 1e-4 else { return nil }
                let v = ((x - a.x) * (c.z - a.z) - (z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)) / area
                guard v >= 0, w >= 0, v + w <= 1 else { return nil }
                return (a.y + (b.y - a.y) * v + (c.y - a.y) * w, a.layer)
            }
        }
    }
}
