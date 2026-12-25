import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2155: the western precinct of Horyuji, the studio's model of its
/// ten buildings round the gravel court: as it was passed; the 64 m ground
/// under it at the surveyed heights and cut to the level court with no hole
/// left; no ground through the gravel, a cloister's floor or a step, and none
/// of its parts in the air; the outlines it replaces not drawn again and
/// its neighbours' drawn. (`Map3DLandmarkRegistryTests` holds its hashes, size
/// and budgets.)
final class Map3DHoryujiSaiinTests: XCTestCase {
    private static let landmark = Map3DHoryujiSaiin.registration
    /// The studio's origin, the middle of the court, its gravel's height over
    /// the sea and how far that is over the model's foot.
    private static let origin = (latitude: 34.614340, longitude: 135.734260)
    private static let zero: Float = 59.25, datum: Float = 3
    /// From the studio's origin to where it is registered.
    private static let shift = (east: Float(2.67), north: Float(2.55))
    /// The gravel, and the stone of the paths, floors, steps and platforms.
    private static let gravel: Set<UInt32> = [Map3DPalette.terrazzo], stone: Set<UInt32> = [Map3DPalette.concrete, Map3DPalette.limestoneWarm]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, so the buildings stand on their own outlines.
    func testItStandsAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual(Float((to.x - from.x) / metre), Self.shift.east, accuracy: 0.02)
        XCTAssertEqual(Float(-(to.y - from.y) / metre), Self.shift.north, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 9_276), (false, 4_126)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + Self.shift.east, $0.y + Self.shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -48.91, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 54.26, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -54.49, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 59.58, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -3, accuracy: 0.011)
            // The tip of the pagoda, over its middle; the ends of the main
            // hall's ridge.
            let tip = try XCTUnwrap(corners.max { $0.z < $1.z })
            XCTAssertEqual(tip.z, 32.50, accuracy: 0.011)
            XCTAssertEqual(tip.x, -13.54, accuracy: 0.5)
            XCTAssertEqual(tip.y, -12.92, accuracy: 0.5)
            XCTAssertEqual(try XCTUnwrap(corners.filter { abs($0.x - 17.9) < 8 && abs($0.y + 7.3) < 8 }.map(\.z).max()), 17.37, accuracy: 0.02)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings the ground is the surveyed one, the
    /// studio's zero where the registration says, no gravel, floor or step under
    /// what the map lays, and every part's foot, near and far, in the ground.
    func testItStandsOnTheSurveyedGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let corners = builder.surveyedCorners(of: Map3DHoryujiSaiin.ground, frame: frame)
            XCTAssertEqual(corners.count, Map3DHoryujiSaiin.ground.corners.count, "every corner listed is one of the grid's")
            for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001) }
            XCTAssertEqual(Self.foot(builder) + Self.datum, Self.zero, accuracy: 0.03)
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
        }.filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 130 } })
        /// The laid ground over the model's foot.
        func height(_ x: Float, _ y: Float) -> Float? { laid.heights(x, -y).max().map { $0 - foot } }
        // No hole anywhere in or round the court: each 1.1 m, between the lines.
        var holes: [SIMD2<Float>] = [], deepest: Float = 0
        for x in stride(from: Float(-62.37), to: 62, by: 1.1) {
            for y in stride(from: Float(-68.13), to: 68, by: 1.1) {
                guard let top = height(x, y) else { holes.append(SIMD2(x, y)); continue }
                deepest = min(deepest, top - (builder.steadyGround(x: x, z: -y) - foot))
            }
        }
        XCTAssertEqual(holes, [], "the ground is open")
        XCTAssertLessThan(deepest, -2)
        XCTAssertGreaterThan(deepest, -3.2)
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            for (name, colours, least) in [("gravel", Self.gravel, 12_000), ("stone", Self.stone, 5_000)] {
                let paved = Tops(stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at -> [Map3DPoint]? in
                    let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    guard corners.allSatisfy({ colours.contains($0.color) }) else { return nil }
                    let ring = corners.map { Map3DPoint($0.x, $0.z, -$0.y) }, normal = (ring[1] - ring[0]).cross(ring[2] - ring[0])
                    return abs(normal.y) > 0.7 * normal.length ? ring : nil
                })
                var open = 0, under: [SIMD2<Float>] = []
                for x in stride(from: Float(-51.87), to: 52, by: 0.6) {
                    for y in stride(from: Float(-57.13), to: 58, by: 0.6) {
                        // Off its very edge, where the slope outside starts.
                        guard [(0.05, 0), (-0.05, 0), (0, 0.05), (0, -0.05)].allSatisfy({ !paved.heights(x + $0.0, -y + $0.1).isEmpty }),
                              let top = paved.heights(x, -y).max(), top > 0.5, let ground = height(x, y) else { continue }
                        if ground < top - 0.1 { open += 1 } else { under.append(SIMD2(x, y)) }
                    }
                }
                print("DECISION-2155 \(full ? "near" : "far"): \(open) points of its \(name) in the open, \(under.count) under the ground: \(under.prefix(12))")
                XCTAssertGreaterThan(open, least)
                XCTAssertEqual(under, [], "\(name) under the ground")
            }
        }
        print("DECISION-2155 the ground cut \(-deepest) m at most; \(builder.state.terraces.cuts.pieces.count) cuts")
    }

    /// The lowest corners of each part standing in the ground, not over it.
    private func checkFeet(_ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder), beds = Self.landmark.terraces
        for full in [true, false] {
            var least = Float.infinity
            let feet = Self.feet(Self.landmark.model(full: full))
            for part in feet {
                let under = part.map { corner -> Float in
                    let ground = beds.filter { $0.holds(x: corner.x, y: corner.y) }.map { $0.floor(x: corner.x, y: corner.y) }.min() ?? .infinity
                    return min(ground, builder.steadyGround(x: corner.x, z: -corner.y) - foot) - corner.z
                }.min() ?? 0
                least = min(least, under)
                XCTAssertGreaterThan(under, 0.6, "in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2155 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThan(feet.count, 12)
        }
    }

    /// The outlines it replaces are not drawn again and its
    /// neighbours' are, the hut beside the eastern cloister too; no street and no neighbour stands over a cut.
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
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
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
        var gone = 0, stays = 0, hut = false
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x) < 110, abs(middle.z) < 110 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else { gone += 1; continue }
            stays += 1
            if hypot(middle.x - 52.8, -middle.z + 22.4) < 2 { hut = true }
            for corner in ring + [middle] {
                XCTAssertNil(cuts.piece(at: .init(x: Double(corner.x), z: Double(corner.z))), "the building at \(middle.x), \(-middle.z) over a cut")
            }
        }
        print("DECISION-2155 gone \(gone) stays \(stays)")
        // Six of the ten outlines are in the map; the cloisters' four never were.
        XCTAssertEqual(gone, 6)
        XCTAssertGreaterThan(stays, 5)
        XCTAssertTrue(hut, "the hut 1.4 m from the cloister")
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
            XCTAssertGreaterThan(a.count, 40)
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
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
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
}
