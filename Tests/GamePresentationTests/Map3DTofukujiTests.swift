import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2061: Tofukuji in Kyoto, the studio's model of its halls and of
/// the Tsutenkyo over the Sengyokukan's ravine: as it was passed; the 64 m
/// ground under it at the surveyed heights and the ravine cut out of it with
/// no hole left; the steps of its halls in the open and none of its parts in
/// the air; the streets and the neighbours' houses clear of the cuts.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DTofukujiTests: XCTestCase {
    private static let landmark = Map3DTofukuji.registration
    /// The studio's origin, its zero height over the sea and how far that is
    /// over the model's foot.
    private static let origin = (latitude: 34.9762, longitude: 135.7736)
    private static let zero: Float = 48.84, datum: Float = 13
    /// From the studio's origin to where it is registered.
    private static let shift = (east: Float(11.04), north: Float(71.66))

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, the map's metres between the two places being
    /// the real ones.
    func testItStandsAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual(Float((to.x - from.x) / metre), Self.shift.east, accuracy: 0.02)
        XCTAssertEqual(Float(-(to.y - from.y) / metre), Self.shift.north, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 5_594), (false, 2_198)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + Self.shift.east, $0.y + Self.shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -65.05, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 87.13, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -85.35, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 228.67, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 25.56, accuracy: 0.011, "the main hall's ridge")
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings the ground is the surveyed one, its
    /// zero where the model has it, the halls' steps are over all the map
    /// lays, and every part's foot, near and far, is in the ground.
    func testItStandsOnTheSurveyedGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let corners = builder.surveyedCorners(of: Map3DTofukuji.ground, frame: frame)
            XCTAssertEqual(corners.count, 21, "every corner listed is one of the grid's")
            for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001) }
            XCTAssertEqual(Self.foot(builder) + Self.datum, Self.zero, accuracy: 0.02)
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
        }.filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 220 } })
        /// The ground's height over the studio's zero, at its own metres.
        func height(_ x: Float, _ y: Float) -> Float? {
            laid.heights(x - Self.shift.east, -(y - Self.shift.north)).max().map { $0 - foot - Self.datum }
        }
        // No hole anywhere in the precinct: each 1.3 m, between the lines.
        var holes: [SIMD2<Float>] = [], deepest: Float = 0
        for x in stride(from: Float(-78.37), to: 100, by: 1.3) {
            for y in stride(from: Float(-85.13), to: 240, by: 1.3) {
                guard let top = height(x, y) else { holes.append(SIMD2(x, y)); continue }
                deepest = min(deepest, top - (builder.steadyGround(x: x - Self.shift.east, z: Self.shift.north - y) - foot - Self.datum))
            }
        }
        XCTAssertEqual(holes, [], "the ground is open")
        // The survey has the stream 11 to 13 m under the main hall's court.
        XCTAssertLessThan(deepest, -10)
        let stream = [height(4, 121), height(8, 121), height(12, 121)].compactMap { $0 }
        XCTAssertEqual(stream.count, 3)
        XCTAssertTrue(stream.allSatisfy { $0 < -10 && $0 > -13 }, "the bridge's piers stand in the ravine: \(stream)")
        // Each step of the main hall's and the founder's hall's southern
        // stairs over the ground before it and the land laid on it.
        for (x, y, top) in [(17.7, -0.75, 0.30), (17.8, -0.25, 0.56), (17.8, 0.2, 0.82), (17.8, 0.9, 1.08),
                            (38.5, 214.2, 5.50), (38.7, 214.8, 5.72)] as [(Float, Float, Float)] {
            XCTAssertLessThan(try XCTUnwrap(height(x, y)), top - 0.2, "the step at \(x), \(y)")
        }
        print("DECISION-2061 the ground cut \(-deepest) m at most; \(builder.state.terraces.cuts.pieces.count) cuts")
    }

    /// The lowest corners of each part standing in the ground, not over it.
    private func checkFeet(_ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder), beds = Self.landmark.terraces.filter { $0.surface != .stream }
        for full in [true, false] {
            var least = Float.infinity
            let feet = Self.feet(Self.landmark.model(full: full))
            for part in feet {
                let under = part.map { corner -> Float in
                    let ground = beds.filter { $0.holds(x: corner.x, y: corner.y) }.map { $0.floor(x: corner.x, y: corner.y) }.min() ?? .infinity
                    return min(ground, builder.steadyGround(x: corner.x, z: -corner.y) - foot) - corner.z
                }.min() ?? 0
                least = min(least, under)
                XCTAssertGreaterThan(under, 0.3, "in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2061 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThan(feet.count, 20)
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
                guard Map3DScene.Builder.distance(.zero, from, to) < 250 else { continue }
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
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else { gone += 1; continue }
            stays += 1
            kept += Self.landmark.keeps.filter { Self.inside($0.east, $0.north, ring) }.count
            for corner in ring + [middle] {
                guard let piece = cuts.piece(at: .init(x: Double(corner.x), z: Double(corner.z))) else { continue }
                // Only a court's edge, less than its slope is high, may reach one.
                let depth = Self.landmark.terraces.filter { $0.holds(x: corner.x, y: -corner.z) }
                    .map { builder.steadyGround(x: corner.x, z: corner.z) - Self.foot(builder) - $0.floor(x: corner.x, y: -corner.z) }.max() ?? 0
                XCTAssertLessThan(depth, 0.6, "the building at \(middle.x), \(-middle.z) over cut \(piece)")
            }
        }
        // 25 of its 29 outlines are in the map; the other four never were.
        XCTAssertEqual(gone, 25)
        XCTAssertEqual(kept, 15)
        XCTAssertGreaterThan(stays, 150)
    }

    /// A tree over the ravine stands on its slope, one beside it where it
    /// stood.
    func testTheTreesStandOnTheSlopes() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var builder = try Self.scene(ground, start: 0)
        let spots: [(x: Float, y: Float)] = [(-41, 58), (30, 1)]
        let feet = spots.map { Map3DPoint($0.x, builder.steadyGround(x: $0.x, z: -$0.y), -$0.y) }
        for foot in feet {
            builder.props[builder.key(of: foot), default: []].append(.prop(0, at: foot, forward: Map3DPoint(0, 0, -1), scale: 1, tint: Map3DColor.rgb(0xFFFFFF)))
        }
        builder.seatPropsOnTerraceBeds()
        for (index, foot) in feet.enumerated() {
            let now = try XCTUnwrap(builder.props.values.joined().first { $0.transform[12] == foot.x && $0.transform[14] == foot.z }).transform[13]
            if index == 0 {
                let bed = try XCTUnwrap(Self.landmark.terraces.first { $0.surface == .bank && $0.holds(x: spots[0].x, y: spots[0].y) })
                XCTAssertEqual(now, Self.foot(builder) + bed.floor(x: spots[0].x, y: spots[0].y), accuracy: 0.01)
                XCTAssertLessThan(now, foot.y - 2)
            } else {
                XCTAssertEqual(now, foot.y)
            }
        }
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
            XCTAssertGreaterThan(a.count, 200)
            for (one, other) in zip(a, b) {
                XCTAssertEqual(one.ring.map(\.x), other.ring.map(\.x))
                XCTAssertEqual(one.ring.map(\.y), other.ring.map(\.y))
                XCTAssertEqual(one.ring.map(\.z), other.ring.map(\.z))
            }
            XCTAssertEqual(whole.state.terraces.cuts.pieces.count, part.state.terraces.cuts.pieces.count)
        }
    }

    /// The corners of a cell the player's track runs through stay the
    /// world's, and no other corner of the map is fixed.
    func testTheSurveyLeavesTheTrackAndTheRestOfTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let builder = try Self.scene(ground, start: 0), frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let corners = builder.surveyedCorners(of: Map3DTofukuji.ground, frame: frame), corner = try XCTUnwrap(corners.first)
        var fresh = Map3DFixedLevels()
        XCTAssertTrue(fresh.isEmpty)
        fresh.fix(row: 3, column: 4, height: 5)
        XCTAssertFalse(fresh.isEmpty)
        XCTAssertEqual(fresh.height(row: 3, column: 4), 5)
        XCTAssertNil(fresh.height(row: 3, column: 5))
        XCTAssertNil(fresh.level(row: 3, column: 4), "the cells round it are ordinary ground")
        var held = builder
        held.state.levels = Map3DFixedLevels()
        held.fixSurveyedGrounds(frame: frame, held: [Map3DScene.ChunkKey(column: corner.column, row: corner.row)])
        XCTAssertNil(held.state.levels.height(row: corner.row, column: corner.column))
        XCTAssertEqual(corners.filter { held.state.levels.height(row: $0.row, column: $0.column) == $0.height }.count, 17, "all but the four of that cell")
        // Elsewhere: a map without it, and this one 3 km off.
        XCTAssertNil(builder.state.levels.height(row: corner.row - 50, column: corner.column))
        let fukuoka = GameWorld.newOverseasGame(try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get())
        XCTAssertEqual(builder.surveyedCorners(of: Map3DTofukuji.ground, frame: try XCTUnwrap(RealWorldFrame(world: fukuoka))).count, 0)
    }

    // MARK: -

    /// The model's foot over the map's datum.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its cuts planned.
    private static func scene(_ ground: OverseasGround, start: Int, east: Double = 0, south: Double = 0, half metres: Double = 400) throws -> Map3DScene.Builder {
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
