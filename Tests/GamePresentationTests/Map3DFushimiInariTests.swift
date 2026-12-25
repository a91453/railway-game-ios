import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2076: Fushimi Inari Taisha in Kyoto, the studio's model of the
/// whole shrine in the place of the gate alone: as it was passed; the 64 m
/// ground up the hill at the surveyed heights, the courts cut into it with no
/// hole left; every paved court and step in the open and none of its parts in
/// the air; the neighbours' houses clear of the cuts and drawn.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DFushimiInariTests: XCTestCase {
    private static let landmark = Map3DKyotoFushimiInari.registration
    /// The studio's origin, the gate's middle (OSM way 105449733), its zero
    /// height over the sea, how far that is over the model's foot and how far
    /// the shrine is raised in the game.
    private static let origin = (latitude: 34.9671322, longitude: 135.7726505)
    private static let zero: Float = 39.90, datum: Float = 12, raised: Float = 1.5
    /// From the studio's origin to where it is registered.
    private static let shift = (east: Float(68.69), north: Float(-20.31))
    /// The model's paving and steps.
    private static let paving: Set<UInt32> = [Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.limestoneWarm, Map3DPalette.terrazzo]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, so the gate stands on its own outline.
    func testItStandsAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual(Float((to.x - from.x) / metre), Self.shift.east, accuracy: 0.02)
        XCTAssertEqual(Float(-(to.y - from.y) / metre), Self.shift.north, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration("kansai-fushimi-inari")?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 5_198), (false, 2_098)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + Self.shift.east, $0.y + Self.shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -137.33, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 274.71, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -70.57, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 29.96, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 26.40, accuracy: 0.011)
            // The gate's ridge, and its roof's middle over the origin.
            let roof = corners.filter { abs($0.x) < 9 && abs($0.y) < 17 && $0.z > 8.7 }
            XCTAssertEqual(try XCTUnwrap(roof.map(\.z).max()), 13.6, accuracy: 0.5)
            XCTAssertEqual((roof.map(\.x).min()! + roof.map(\.x).max()!) / 2, 0, accuracy: 0.5)
            XCTAssertEqual((roof.map(\.y).min()! + roof.map(\.y).max()!) / 2, 0, accuracy: 0.5)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings the ground is the surveyed one, the
    /// gate's floor where the registration says, no court, path or step under
    /// what the map lays, and every part's foot, near and far, in the ground.
    func testItStandsOnTheSurveyedGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let corners = builder.surveyedCorners(of: Map3DKyotoFushimiInari.ground, frame: frame)
            XCTAssertEqual(corners.count, Map3DKyotoFushimiInari.ground.corners.count, "every corner listed is one of the grid's")
            for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001) }
            XCTAssertEqual(Self.foot(builder) + Self.datum, Self.zero + Self.raised, accuracy: 0.03)
            XCTAssertEqual(builder.state.terraces.stands[Self.landmark.id], true)
            guard seen.insert(Self.landmark.terraces.flatMap(\.ring).map { builder.steadyGround(x: $0.x, z: -$0.y) }).inserted else { continue }
            checkGround(builder)
            checkFeet(builder)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// Lays the ground with its cuts and looks down on it.
    private func checkGround(_ planned: Map3DScene.Builder) {
        var builder = planned
        builder.target = .base
        builder.addGround(water: false)
        builder.addTrenches()
        let foot = Self.foot(builder)
        let laid = Tops(builder.meshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 270 && abs($0.z) < 130 } })
        /// The laid ground over the model's foot.
        func height(_ x: Float, _ y: Float) -> Float? { laid.heights(x, -y).max().map { $0 - foot } }
        // No hole anywhere round the courts: each 1.1 m, between the lines.
        var holes: [SIMD2<Float>] = [], deepest: Float = 0
        for x in stride(from: Float(-112.37), to: 64, by: 1.1) {
            for y in stride(from: Float(-37.13), to: 66, by: 1.1) {
                guard let top = height(x, y) else { holes.append(SIMD2(x, y)); continue }
                deepest = min(deepest, top - (builder.steadyGround(x: x, z: -y) - foot))
            }
        }
        XCTAssertEqual(holes, [], "the ground is open")
        // The bank behind the main hall, 4 to 5 m high in the survey too.
        XCTAssertLessThan(deepest, -4)
        XCTAssertGreaterThan(deepest, -5.5)
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            let paved = Tops(stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at -> [Map3DPoint]? in
                let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                guard corners.allSatisfy({ Self.paving.contains($0.color) }) else { return nil }
                let ring = corners.map { Map3DPoint($0.x, $0.z, -$0.y) }, normal = (ring[1] - ring[0]).cross(ring[2] - ring[0])
                return abs(normal.y) > 0.7 * normal.length ? ring : nil
            })
            var open = 0, under: [SIMD2<Float>] = []
            for x in stride(from: Float(-205.87), to: 206, by: 0.6) {
                for y in stride(from: Float(-50.13), to: 50, by: 0.6) {
                    guard let top = paved.heights(x, -y).max(), let ground = height(x, y) else { continue }
                    if ground < top - 0.02 { open += 1 } else { under.append(SIMD2(x, y)) }
                }
            }
            print("DECISION-2076 \(full ? "near" : "far"): \(open) points of its paving in the open, \(under.count) under the ground: \(under.prefix(12))")
            XCTAssertGreaterThan(open, 8_000)
            XCTAssertLessThan(under.count, 12, "paving under the ground")
        }
        print("DECISION-2076 the ground cut \(-deepest) m at most; \(builder.state.terraces.cuts.pieces.count) cuts")
    }

    /// The lowest corners of each part standing in the ground, not over it.
    private func checkFeet(_ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder), beds = Self.landmark.terraces
        for full in [true, false] {
            var least = Float.infinity, hung = 0
            let feet = Self.feet(Self.landmark.model(full: full))
            for part in feet {
                let under = part.map { corner -> Float in
                    let ground = beds.filter { $0.holds(x: corner.x, y: corner.y) }.map { $0.floor(x: corner.x, y: corner.y) }.min() ?? .infinity
                    return min(ground, builder.steadyGround(x: corner.x, z: -corner.y) - foot) - corner.z
                }.min() ?? 0
                // The inner hall's five paper streamers and the main hall's
                // two bargeboards hang from their roofs.
                if under < 0, part.allSatisfy({ $0.x > -27.5 && $0.x < 2.5 && $0.y > 16 && $0.y < 34 && $0.z > 16 }) { hung += 1; continue }
                least = min(least, under)
                XCTAssertGreaterThan(under, 0.8, "in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2076 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThan(feet.count, 20)
            XCTAssertEqual(hung, full ? 7 : 0)
        }
    }

    /// The map's own outlines of its halls are not drawn again and its
    /// neighbours' are; no street and no neighbour stands over a cut.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world)), cuts = builder.state.terraces.cuts

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 260 else { continue }
                streets += 1
                for step in 0...20 {
                    let p = from + (to - from) * (Float(step) / 20)
                    for turn in 0..<8 {
                        let angle = Float(turn) * .pi / 4
                        XCTAssertNil(cuts.piece(at: .init(x: Double(p.x + cos(angle) * half), z: Double(p.z + sin(angle) * half))), "a \(road.kind) over a cut at \(p.x), \(-p.z)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(streets, 10)

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone = 0, stays = 0, kept = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x) < 215, abs(middle.z) < 90 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else { gone += 1; continue }
            stays += 1
            kept += Self.landmark.keeps.filter { Self.inside($0.east, $0.north, ring) }.count
            for corner in ring + [middle] {
                XCTAssertNil(cuts.piece(at: .init(x: Double(corner.x), z: Double(corner.z))), "the building at \(middle.x), \(-middle.z) over a cut")
            }
        }
        // 10 of its 12 outlines are in the map; the basin's and the stable's
        // never were.
        XCTAssertEqual(gone, 10)
        XCTAssertEqual(kept, 1)
        XCTAssertGreaterThan(stays, 50)
    }

    /// A chunk built apart, holding a part of it, has the same ground and
    /// the same cuts.
    func testAChunkBuiltApartHasTheSameGround() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let whole = try Self.scene(ground, start: 0), metre = Double(WorldCoordinate.unitsPerMetre)
        for (east, south) in [(-300.0, -300.0), (300, 300)] {
            let part = try Self.scene(ground, start: 0, east: east * metre, south: south * metre, half: 290)
            let (a, b) = (whole.state.terraces.beds, part.state.terraces.beds)
            XCTAssertEqual(a.count, b.count)
            XCTAssertGreaterThan(a.count, 100)
            for (one, other) in zip(a, b) {
                XCTAssertEqual(one.ring.map(\.x), other.ring.map(\.x))
                XCTAssertEqual(one.ring.map(\.y), other.ring.map(\.y))
                XCTAssertEqual(one.ring.map(\.z), other.ring.map(\.z))
            }
            XCTAssertEqual(whole.state.terraces.cuts.pieces.count, part.state.terraces.cuts.pieces.count)
        }
    }

    // MARK: -

    /// The model's foot over the map's datum.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its cuts planned.
    private static func scene(_ ground: OverseasGround, start: Int, east: Double = 0, south: Double = 0, half metres: Double = 450) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = metres * Double(WorldCoordinate.unitsPerMetre), x = at.x + east, y = at.y + south
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: x - half, minY: y - half, maxX: x + half, maxY: y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return builder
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
        // A part that stands on no lower one, nor hangs from one beside it.
        let near: Float = 0.2
        return boxes.enumerated().filter { index, box in
            !boxes.enumerated().contains { other, b in
                other != index && b.low.z < box.low.z - 0.001 && b.high.z >= box.low.z - 0.05
                    && b.low.x < box.high.x + near && b.high.x > box.low.x - near && b.low.y < box.high.y + near && b.high.y > box.low.y - near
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
