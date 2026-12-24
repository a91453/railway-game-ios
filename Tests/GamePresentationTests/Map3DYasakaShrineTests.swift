import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1993: Yasaka Shrine in Kyoto, the studio's model of the whole
/// precinct on the slope of Higashiyama: as it was passed, over the very
/// ground it was surveyed on; its paving and stairs open to the sky (the
/// map's ground cut away where it lay over them) and none of its buildings
/// in the air; the streets clear of it and the real buildings round it left
/// as they were.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DYasakaShrineTests: XCTestCase {
    private static let landmark = Map3DYasakaShrine.registration
    /// The studio's origin, the middle of the main hall, from which it
    /// measured everything, and its paving's datum there over the model's
    /// foot.
    private static let origin = (latitude: 35.00361, longitude: 135.77861)
    private static let datum: Float = 10

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the main hall's ridge and the stone
    /// torii's top. It is registered at the middle of its footprint, 29 m
    /// from the studio's origin, and stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 4_492), (false, 1_890)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -115, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 71.86, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -92.95, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 53.52, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 15.21, accuracy: 0.011, "the main hall's ridge")
            // The torii over the southern approach, the west gate's ridge.
            func top(_ x: ClosedRange<Float>, _ y: ClosedRange<Float>) -> Float? {
                corners.filter { x.contains($0.x) && y.contains($0.y) }.map(\.z).max()
            }
            XCTAssertEqual(try XCTUnwrap(top(-17 ... -3, -92 ... -89)), 11.15, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(top(-104 ... -92, 7 ... 20)), full ? 3.66 : 3.44, accuracy: 0.011)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings, nothing the map lays as ground is
    /// over its paving or stairs, and the foot of every part of it, near and
    /// far, is in the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let heights = Self.landmark.terraces.flatMap(\.ring).map { builder.steadyGround(x: $0.x, z: -$0.y) }
            guard seen.insert(heights).inserted else { continue }
            XCTAssertEqual(builder.state.terraces.stands[Self.landmark.id], true)
            try checkPaving(builder)
            checkFeet(builder)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// Lays the ground and looks down on every terrace each half metre.
    private func checkPaving(_ planned: Map3DScene.Builder) throws {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 130 } })
        let foot = Self.foot(builder)
        let model = Self.landmark.model(full: true)
        let body = Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }
        })
        var spots = 0
        for (index, terrace) in Self.landmark.terraces.enumerated() {
            let xs = terrace.ring.map(\.x), ys = terrace.ring.map(\.y)
            var most = -Float.infinity, bare = 0, here = 0, uncut = -Float.infinity
            for x in stride(from: xs.min()! + 0.17, to: xs.max()!, by: 0.5) {
                for y in stride(from: ys.min()! + 0.17, to: ys.max()!, by: 0.5) where terrace.holds(x: x, y: y) {
                    here += 1
                    let floor = foot + terrace.floor(x: x, y: y)
                    if let top = laid.heights(x, -y).max() { most = max(most, top - floor) }
                    uncut = max(uncut, builder.steadyGround(x: x, z: -y) - floor)
                    // It is the model's own paving that shows there, over
                    // the ground laid again 0.24 m under it.
                    if !body.heights(x, -y).contains(where: { $0 > floor - 0.2 }) { bare += 1 }
                }
            }
            spots += here
            print("DECISION-1993 terrace \(index): the ground \(uncut) m over its paving at most before the cut, \(most) m after, \(bare) of \(here) bare")
            XCTAssertLessThan(most, -0.42, "the ground, or the land laid 0.42 m over it, over terrace \(index)")
            XCTAssertLessThan(Float(bare), Float(here) * 0.05, "terrace \(index) is not the model's paving")
        }
        XCTAssertGreaterThan(spots, 10_000)
    }

    /// The lowest corners of each part standing in the ground, not over it.
    private func checkFeet(_ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder)
        for full in [true, false] {
            let feet = Self.feet(Self.landmark.model(full: full))
            var least = Float.infinity
            for part in feet {
                let under = part.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot - $0.z }.min() ?? 0
                least = min(least, under)
                XCTAssertGreaterThan(under, 0.5, "a building in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-1993 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThan(feet.count, 35)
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
        print("DECISION-1993 the nearest streets' edges: \(streets)")
        XCTAssertGreaterThan(try XCTUnwrap(streets.values.min()), 0, "a street through it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], kept = 0, stays = 0, neighbour = Float.infinity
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
            kept += Self.landmark.keeps.filter { Self.inside($0.east, $0.north, ring) }.count
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-1993 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(stays, 200)
        XCTAssertGreaterThan(neighbour, 0.3)
        // The shrine's own outlines go, those it bends round do not.
        XCTAssertEqual(gone.count, 32)
        XCTAssertEqual(kept, 4)
        let walls = try XCTUnwrap(builder.state.terraces.walls[id])
        print("DECISION-1993 \(walls.triangleCount) triangles of walls, \(builder.state.terraces.cuts.pieces.count) cuts")
        XCTAssertLessThan(walls.triangleCount, 800)
    }

    // MARK: -

    /// The model's foot over the map's datum.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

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

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The lowest corners of each separate building or paved piece: the parts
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
