import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2116: the rugby stadium of Hanazono in Higashi-Osaka, the
/// studio's model: as it was passed, where it was surveyed, nothing the map
/// lays as ground over its paving or turf, no foot of it in the air, and of
/// the real buildings round it its own two stands' outlines alone not drawn
/// again. (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHanazonoRugbyStadiumTests: XCTestCase {
    private static let landmark = Map3DHanazonoRugbyStadium.registration
    /// The studio's origin, on the turf, from which it measured everything,
    /// and how deep the model's bases go under its ground there.
    private static let origin = (latitude: 34.66894, longitude: 135.62639), base: Float = 3
    /// The registered middle from that origin, metres east and north.
    private static let shift = (east: Float(-6.90), north: Float(-16.79))

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the main stand's flat roof in the
    /// west, the four masts' lamps, the brick forecourt in the south and the
    /// east stand's blue band.
    func testItStandsAsSurveyed() throws {
        let ground = try Self.kansai()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual(Float((to.x - from.x) / metre), Self.shift.east, accuracy: 0.02)
        XCTAssertEqual(Float(-(to.y - from.y) / metre), Self.shift.north, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_598), (false, 1_548)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            func box(_ name: String, _ expected: [Float], where picked: (Map3DVertex) -> Bool) throws {
                let points = model.vertices.filter(picked).map { SIMD3($0.x + Self.shift.east, $0.y + Self.shift.north, $0.z - Self.base) }
                let found = try [points.map(\.x).min(), points.map(\.x).max(), points.map(\.y).min(), points.map(\.y).max(),
                                 points.map(\.z).min(), points.map(\.z).max()].map { try XCTUnwrap($0, name) }
                for (found, wanted) in zip(found, expected) { XCTAssertEqual(found, wanted, accuracy: 0.02, "\(name) \(full)") }
            }
            try box("the whole", [-99.33, 85.53, -140.18, 106.60, -3, 37]) { _ in true }
            try box("the main stand's roof", [-97.08, -42.25, -84.52, 56.47, 26.20, 27.60]) { $0.color == Map3DPalette.roof && $0.z - Self.base > 20 }
            try box("the lamps", [-80.95, 85.53, -124.52, 106.59, 33.40, 37]) { $0.color == Map3DPalette.signBracket && $0.z - Self.base > 33 }
            try box("the forecourt", [-5.06, 62.55, -140.18, -102.43, 0.20, 0.20]) { $0.color == Map3DPalette.redBrick }
            let blue = model.vertices.filter { $0.color == Map3DPalette.canopy }.map { $0.x + Self.shift.east }
            XCTAssertGreaterThan(try XCTUnwrap(blue.min()), 15, "the blue seats in the east \(full)")
        }
    }

    /// Its windows alone are glass, all upright, lit after dark.
    func testOnlyItsWindowsAreGlass() {
        for full in [true, false] {
            let vertices = Self.landmark.model(full: full).vertices
            XCTAssertTrue(vertices.contains { $0.color == Map3DPalette.paneSky })
            XCTAssertTrue(vertices.allSatisfy { ($0.layer == LandmarkMesh.plain) == ($0.color != Map3DPalette.paneSky) }, "\(full)")
            XCTAssertTrue(vertices.allSatisfy { $0.layer == LandmarkMesh.plain || ($0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02) }, "\(full)")
        }
    }

    /// From each of Kansai's beginnings nothing the map lays as ground, the
    /// park with it, is over its paving, turf or forecourt, near and far;
    /// every base goes well down into the ground, and its paving's edge is
    /// no more than a metre over what lies beside it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try Self.kansai()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let round = stride(from: Float(-130), through: 130, by: 10).flatMap { y in
                stride(from: Float(-100), through: 100, by: 10).map { builder.steadyGround(x: $0, z: -y) }
            }
            guard seen.insert(round).inserted else { continue }
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink, laid = try Self.laid(builder, ground)
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                var floors: [[Map3DPoint]] = [], deepest = Float.infinity
                for v in model.vertices where v.z < 0.01 { deepest = min(deepest, builder.steadyGround(x: v.x, z: -v.y) - foot) }
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    if t[0].nz > 0.9, t.allSatisfy({ $0.z < Self.base + 0.4 }) { floors.append(t.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }) }
                }
                let tops = Tops(floors)
                var spots = 0, least = Float.infinity, most = -Float.infinity
                for x in stride(from: Float(-92.3), through: 92.4, by: 0.5) {
                    for y in stride(from: Float(-123.3), through: 123.4, by: 0.5) {
                        guard let floor = tops.heights(x, -y).max() else { continue }
                        spots += 1
                        let over = floor - (try XCTUnwrap(laid.heights(x, -y).max(), "no ground at \(x), \(y)"))
                        least = min(least, over)
                        most = max(most, over)
                    }
                }
                print("DECISION-2116 \(full ? "near" : "far"): \(spots) spots of paving and turf \(least) to \(most) m over the ground; its feet \(deepest) m in the ground at least")
                XCTAssertGreaterThan(spots, 100_000)
                XCTAssertGreaterThan(least, 0.05, "the ground over its floor")
                XCTAssertLessThan(most, 1, "a ledge, not a kerb")
                XCTAssertGreaterThan(deepest, 1.5, "a foot in the air")
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// Of the buildings its own west and north stands' outlines alone (ways
    /// 1047327212 and 619628134) are not drawn again, no other is within
    /// it, and no road is.
    func testOnTheMap() throws {
        let ground = try Self.kansai()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world)), map = try Self.map(builder, ground)
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        var streets = 0, street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                streets += 1
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        XCTAssertGreaterThan(streets, 20, "Osaka's own base map")
        XCTAssertGreaterThan(street, 2, "a road under it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, inside = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            inside += points.filter { Self.inside($0.x, $0.y, ring) }.count
        }
        print("DECISION-2116 the nearest road's edge \(street) m away of \(streets); not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 250 m")
        XCTAssertEqual(gone.count, 2, "its own outlines alone")
        for (x, y, name) in [(Float(-72.1), Float(16.9), "the west stand"), (-18.8, 97.3, "the north stand")] {
            XCTAssertTrue(gone.contains { hypot($0.x - x, $0.y - y) < 3 }, name)
        }
        XCTAssertGreaterThan(stays, 100)
        XCTAssertEqual(inside, 0, "a corner of it in a building beside it")
    }

    /// In a scene as the game builds it, no tree or street lamp of the map's
    /// stands on it, though the base map has all of it in a park.
    func testNoTreeStandsOnIt() throws {
        let ground = try Self.kansai(), builder = try Self.scene(ground, start: 0, half: 160)
        let tiles = try Self.tiles(ground), plan = Tops(Self.triangles(of: Self.landmark.model(full: true)))
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                               baseMap: tiles, cityTiles: [], heights: ground.heights, lineBands: nil, railways: nil, temples: nil)
        let props = scene.chunks.flatMap(\.props)
        XCTAssertGreaterThan(props.count, 5, "the streets beside it")
        XCTAssertEqual(props.filter { !plan.heights($0.transform[12], $0.transform[14]).isEmpty }.count, 0)
    }

    // MARK: -

    private static func kansai() throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
    }

    private static func tiles(_ ground: OverseasGround) throws -> BaseMapTiles {
        try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
    }

    private static func map(_ builder: Map3DScene.Builder, _ ground: OverseasGround) throws -> Map3DBaseMap {
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        return Map3DBaseMap(tiles: try tiles(ground), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
    }

    /// The ground as the map lays it round it, and the base map's land on it.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in try map(builder, ground).areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 170 && abs($0.z) < 200 } })
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it.
    private static func scene(_ ground: OverseasGround, start: Int, half metres: Double = 400) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = metres * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.levelGround(under: world.railwaySnapshot())
        return builder
    }

    private static func triangles(of model: LandmarkMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, $0.z, -$0.y) }
        }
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
