import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2158: the Meganebashi in Isahaya Park, the studio's model of
/// the double stone arch and its pond: as it was passed and where it was
/// surveyed; its pond 7 m over the sea in ground at the surveyed height; the
/// steps at both ends on the park's ground, no foot in the air, the banks'
/// slopes with no hole beside them; the street and the railways clear of it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DIsahayaMeganebashiTests: XCTestCase {
    private static let landmark = Map3DIsahayaMeganebashi.registration
    /// The studio's origin, the bridge's middle pier on the pond's surface;
    /// that surface over the sea, and over the model's foot.
    private static let origin = (latitude: 32.845436, longitude: 130.049082)
    private static let pond: Float = 7, datum: Float = 2.5
    /// From the studio's origin to where it is registered.
    private static let shift = SIMD2<Float>(4.055, -0.31)
    /// The bridge's way, from its middle to its northern end, and how far
    /// its steps reach.
    private static let way = SIMD2<Float>(0.3846, 0.9231), reach: Float = 19.11

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it.
    func testItStandsAsSurveyed() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try Self.kyushu()))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let moved = SIMD2(Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
        XCTAssertEqual(moved.x, Self.shift.x, accuracy: 0.01)
        XCTAssertEqual(moved.y, Self.shift.y, accuracy: 0.01)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "fukuoka")
        for (full, triangles) in [(true, 4_416), (false, 1_950)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let points = model.vertices.map { SIMD3($0.x + moved.x, $0.y + moved.y, $0.z - Self.datum) }
            let low = points.reduce(points[0]) { pointwiseMin($0, $1) }, high = points.reduce(points[0]) { pointwiseMax($0, $1) }
            for (axis, least, most) in [(0, -24.81, 32.92), (1, -24.60, 23.98), (2, -2.50, 11.20)] as [(Int, Float, Float)] {
                XCTAssertEqual(low[axis], least, accuracy: 0.02, "\(full) \(axis)")
                XCTAssertEqual(high[axis], most, accuracy: 0.02, "\(full) \(axis)")
            }
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kyushu's beginnings: the ground's corners the surveyed
    /// ones and the pond 7 m over the sea; one step up from the park's
    /// ground to the bridge at either end; nothing of the ground over the
    /// pond, the banks or the bridge, and no hole round them; the model's
    /// foot in the ground all the way round.
    func testItStandsInTheParksGroundWhereverTheGameBegan() throws {
        let ground = try Self.kyushu()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let corners = builder.surveyedCorners(of: Map3DIsahayaMeganebashi.ground, frame: frame)
            XCTAssertEqual(corners.count, Map3DIsahayaMeganebashi.ground.corners.count, "every corner listed is one of the grid's")
            for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001) }
            XCTAssertEqual(Self.foot(builder) + Self.datum, Self.pond, accuracy: 0.02, "the pond over the sea")
            XCTAssertEqual(builder.state.terraces.stands[Self.landmark.id], true)
            guard seen.insert(Self.landmark.terraces.flatMap(\.ring).map { builder.steadyGround(x: $0.x, z: -$0.y) }).inserted else { continue }
            let laid = try Self.laid(builder, ground)
            for full in [true, false] {
                checkSteps(builder, laid, full: full)
                checkBanks(builder, laid, full: full)
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The lowest tread at each end, 2.29 m over the pond, one step over
    /// the ground, the lawn and the lane laid before it.
    private func checkSteps(_ builder: Map3DScene.Builder, _ laid: Tops, full: Bool) {
        let shell = Tops(Self.triangles(full: full, builder))
        for end: Float in [1, -1] {
            var least = Float.infinity, most: Float = 0
            for side in stride(from: Float(-2), through: 2, by: 0.5) {
                let across = SIMD2(-Self.way.y, Self.way.x) * side
                let on = Self.way * end * (Self.reach - 0.26) + across - Self.shift, before = Self.way * end * (Self.reach + 0.4) + across - Self.shift
                guard let tread = shell.heights(on.x, -on.y).max(), let floor = laid.heights(before.x, -before.y).max() else {
                    XCTFail("no step or no ground at \(on)")
                    continue
                }
                XCTAssertEqual(tread, Self.pond + 2.29, accuracy: 0.03)
                // The lane to the northern end lies on the ground too.
                let lane = builder.steadyGround(x: before.x, z: -before.y) + Map3DScene.Builder.lift(of: .minor)
                least = min(least, tread - max(floor, end > 0 ? lane : floor))
                most = max(most, tread - floor)
            }
            print("DECISION-2158 \(full ? "near" : "far"), the \(end > 0 ? "north" : "south") end: \(least) to \(most) m up to its lowest step")
            XCTAssertGreaterThan(least, 0.03, "the ground over the lowest step")
            XCTAssertLessThan(most, 0.4, "the lowest step in the air")
        }
    }

    /// Looking down on it: over the model's plan none of the ground is over
    /// the model; beside it the ground or its slopes are there, over the
    /// model's foot and not over the banks' edge by more than half a metre.
    private func checkBanks(_ builder: Map3DScene.Builder, _ laid: Tops, full: Bool) {
        let shell = Tops(Self.triangles(full: full, builder)), foot = Self.foot(builder)
        let water = Tops((builder.state.terraces.walls[Self.landmark.id]).map(Self.triangles) ?? [])
        var over = 0, holes: [SIMD2<Float>] = [], rim: [Float] = [], buried = Float.infinity, wet = 0
        for x in stride(from: Float(-34), through: 34, by: 0.37) {
            for y in stride(from: Float(-30), through: 30, by: 0.37) {
                let ground = laid.heights(x, -y).max(), own = shell.heights(x, -y)
                if let top = own.max() {
                    // Only a footing is there, lower than the water: it
                    // is under the ground.
                    guard top > Self.pond + 0.1 else {
                        XCTAssertGreaterThan(ground ?? 0, top + 0.5, "a footing bare at \(x), \(y)")
                        continue
                    }
                    over += 1
                    let level = own.filter { $0 < foot + 4.9 }.max() ?? top
                    // The short steep bank beside the steps laps over its edge.
                    if let ground, ground > level + 0.5 { XCTFail("the ground \(ground - level) m over it at \(x), \(y)") }
                    // The game's water, just over the model's own.
                    if abs(level - Self.pond - 0.15) < 0.005 {
                        wet += 1
                        XCTAssertEqual(water.heights(x, -y).max() ?? 0, Self.pond + 0.25, accuracy: 0.01, "no water at \(x), \(y)")
                    }
                } else if let ground {
                    if [(0.4, 0), (-0.4, 0), (0, 0.4), (0, -0.4)].contains(where: { !shell.heights(x + $0.0, -(y + $0.1)).filter { $0 < foot + 0.1 }.isEmpty }) {
                        rim.append(ground - foot)
                        buried = min(buried, ground - foot)
                    }
                } else {
                    holes.append(SIMD2(x, y))
                }
            }
        }
        print("DECISION-2158 \(full ? "near" : "far"): \(over) spots on it, \(wet) of water; the ground \(buried) to \(rim.max() ?? 0) m over its foot at \(rim.count) spots round it")
        XCTAssertEqual(holes, [], "the ground is open")
        XCTAssertGreaterThan(over, 10_000)
        XCTAssertGreaterThan(wet, 5_000)
        XCTAssertGreaterThan(rim.count, 200)
        XCTAssertGreaterThan(buried, 2.5, "its foot in the air")
    }

    /// The map's own lake (way 484351489), which would lie as high as the
    /// ground, is cut away whole and is no lake to swim on; no street or
    /// house of the map stands on it or over a cut.
    func testOnTheMap() throws {
        let ground = try Self.kyushu(), tiles = try Self.tiles(ground)
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world)), cuts = builder.state.terraces.cuts
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let sunk = map.sinkingLakes(in: builder.state.terraces.ponds)
        let changed = map.areas.indices.filter { map.areas[$0].isLake != sunk.areas[$0].isLake }
        XCTAssertEqual(changed.count, 1)
        for p in map.areas[try XCTUnwrap(changed.first)].rings.joined() {
            XCTAssertNotNil(cuts.piece(at: .init(x: p.x, z: p.z)), "the lake's shore at \(p.x), \(-p.z) is left")
        }
        var clear = Float.infinity, streets = 0
        let points = [true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { Map3DPoint($0.x, 0, -$0.y) }
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 60 else { continue }
                streets += 1
                clear = min(clear, (points.map { Map3DScene.Builder.distance($0, from, to) }.min() ?? .infinity) - half)
                for step in 0...40 {
                    let p = from + (to - from) * (Float(step) / 40)
                    XCTAssertNil(cuts.piece(at: .init(x: Double(p.x), z: Double(p.z))), "a \(road.kind) over a cut at \(p.x), \(-p.z)")
                }
            }
        }
        print("DECISION-2158 \(streets) pieces of street, the nearest edge \(clear) m from it")
        XCTAssertGreaterThan(streets, 2)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        builder.target = .near
        func triangles(_ b: Map3DScene.Builder) -> Int { b.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var stays = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            XCTAssertGreaterThan(triangles(alone), placed, "the house at \(middle.x), \(-middle.z) is not drawn")
            stays += 1
            XCTAssertFalse((ring + [middle]).contains { cuts.piece(at: .init(x: Double($0.x), z: Double($0.z))) != nil }, "a house over a cut at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2158 \(stays) houses within 250 m, all drawn")
        XCTAssertGreaterThan(stays, 0)
    }

    /// The map's trees keep off the bridge and the pond, and one over a
    /// slope stands on it.
    func testNoTreeStandsOnIt() throws {
        var builder = try Self.scene(try Self.kyushu(), start: 0)
        XCTAssertTrue(Self.landmark.clearsProps)
        let slope = try XCTUnwrap(Map3DIsahayaMeganebashi.slopes.max { Self.area($0) < Self.area($1) })
        let middle = slope.ring.reduce(SIMD2<Float>.zero) { $0 + SIMD2($1.x, $1.y) / Float(slope.ring.count) }
        let foot = Map3DPoint(middle.x, builder.steadyGround(x: middle.x, z: -middle.y), -middle.y)
        builder.props[builder.key(of: foot), default: []].append(.prop(0, at: foot, forward: Map3DPoint(0, 0, -1), scale: 1, tint: Map3DColor.rgb(0xFFFFFF)))
        builder.seatPropsOnTerraceBeds()
        let now = try XCTUnwrap(builder.props.values.joined().first { $0.transform[12] == foot.x && $0.transform[14] == foot.z }).transform[13]
        XCTAssertEqual(now, Self.foot(builder) + slope.floor(x: middle.x, y: middle.y), accuracy: 0.01)
        XCTAssertLessThan(now, foot.y - 0.3)
    }

    /// A chunk built apart, holding a part of it, has the same cuts.
    func testAChunkBuiltApartHasTheSameGround() throws {
        let ground = try Self.kyushu(), whole = try Self.scene(ground, start: 0)
        for off in [(-300.0, -300.0), (300, 300)] {
            let part = try Self.scene(ground, start: 0, off: off, half: 290), (a, b) = (whole.state.terraces.beds, part.state.terraces.beds)
            XCTAssertFalse(a.isEmpty)
            XCTAssertEqual(a.map { $0.ring.flatMap { [$0.x, $0.y, $0.z] } }, b.map { $0.ring.flatMap { [$0.x, $0.y, $0.z] } })
            XCTAssertEqual(whole.state.terraces.cuts.pieces.count, part.state.terraces.cuts.pieces.count)
        }
    }

    /// The real lines for sale (the Nishi Kyushu Shinkansen, the Nagasaki
    /// line) run clear of it, so buying one does not take it away.
    @MainActor
    func testTheRealLinesRunClearOfIt() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try Self.kyushu()))), metre = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        var nearest = Double.infinity, name = ""
        for line in try FukuokaRailwaysTests.railways().lines {
            let points = line.points.map { point in
                let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return SIMD2((at.x - middle.x) / metre, -(at.y - middle.y) / metre)
            }
            for (a, b) in zip(points, points.dropFirst()) where min((a * a).sum(), (b * b).sum()) < 9_000_000 {
                let way = b - a, t = max(0, min(1, -(a * way).sum() / max((way * way).sum(), 1e-9))), p = a + way * t, d = (p * p).sum().squareRoot()
                if d < nearest { (nearest, name) = (d, line.lineKey) }
            }
        }
        print("DECISION-2158 the nearest real line \(name), \(nearest) m from its middle")
        XCTAssertGreaterThan(nearest, 100)
    }

    // MARK: -

    private static func kyushu() throws -> OverseasGround { try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get() }

    private static func tiles(_ ground: OverseasGround) throws -> BaseMapTiles {
        try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
    }

    private static func area(_ terrace: Map3DLandmarkTerrace) -> Float {
        let r = terrace.ring
        return abs((r[1].x - r[0].x) * (r[2].y - r[0].y) - (r[1].y - r[0].y) * (r[2].x - r[0].x)) / 2
    }

    /// The model's foot over the map's datum.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

    /// Its triangles where they stand in the scene.
    private static func triangles(full: Bool, _ builder: Map3DScene.Builder) -> [[Map3DPoint]] {
        let model = landmark.model(full: full), foot = foot(builder)
        return stride(from: 0, to: model.indices.count - 2, by: 3).map { k in
            (0..<3).map { model.vertices[Int(model.indices[k + $0])] }.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }
        }
    }

    private static func triangles(_ mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its cuts planned.
    private static func scene(_ ground: OverseasGround, start: Int, off: (east: Double, south: Double) = (0, 0), half: Double = 400) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), u = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let x = at.x + off.east * u, y = at.y + off.south * u
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: x - half * u, minY: y - half * u, maxX: x + half * u, maxY: y + half * u),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return builder
    }

    /// The ground as the map lays it round it, cut, with the slopes in the
    /// cuts and the base map's land and lakes on it.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        builder.addTrenches()
        let map = Map3DBaseMap(tiles: try tiles(ground), frame: try XCTUnwrap(RealWorldFrame(world: builder.world)), region: builder.region,
                               originX: builder.originX, originY: builder.originY).sinkingLakes(in: builder.state.terraces.ponds)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in map.areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap(triangles).filter { $0.contains { abs($0.x) < 90 && abs($0.z) < 90 } })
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
}
