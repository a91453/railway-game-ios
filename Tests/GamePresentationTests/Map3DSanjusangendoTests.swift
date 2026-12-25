import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2039: Sanjusangendo in Kyoto, the studio's model of the whole
/// precinct: as it was passed, where it was surveyed, its courts leaning
/// with the ground the map draws there and over it everywhere; the streets
/// clear of it, but for the one through its south gate, and the real
/// buildings round it left as they were.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DSanjusangendoTests: XCTestCase {
    private static let landmark = Map3DSanjusangendo.registration
    /// The studio's origin, the middle of the main hall, from which it
    /// measured everything.
    private static let origin = (latitude: 34.987852, longitude: 135.771744)
    /// The studio's height of a point of the model: the 2.60 m of its bases
    /// and the slope it was laid on taken off again.
    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - lift(v.x, v.y) }
    private static func lift(_ x: Float, _ y: Float) -> Float { 3.35 + 0.012 * x + 0.002 * y }

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box and the tips of the main hall's
    /// ridge, either side of the hall's middle. It is registered at the
    /// middle of its footprint, 17 m from there, and stands where it would
    /// at the hall.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_992), (false, 1_676)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, Self.surveyed($0)) }
            func reach(_ values: [Float]) throws -> (low: Float, high: Float) { (try XCTUnwrap(values.min()), try XCTUnwrap(values.max())) }
            let east = try reach(corners.map(\.x)), north = try reach(corners.map(\.y)), up = try reach(corners.map(\.z))
            XCTAssertEqual(east.low, -51.47, accuracy: 0.02)
            XCTAssertEqual(east.high, 63.67, accuracy: 0.02)
            XCTAssertEqual(north.low, -103.50, accuracy: 0.02)
            XCTAssertEqual(north.high, 71.67, accuracy: 0.02)
            XCTAssertEqual(up.low, -2.60, accuracy: 0.02)
            XCTAssertEqual(up.high, 16.35, accuracy: 0.02)
            // The tips of the main hall's ridge.
            let tips = corners.filter { $0.z > 16.3 }
            let across = try reach(tips.map(\.x)), along = try reach(tips.map(\.y))
            XCTAssertEqual((across.low + across.high) / 2, 0, accuracy: 0.02)
            XCTAssertEqual((along.low + along.high) / 2, 0, accuracy: 0.02)
            XCTAssertGreaterThan(along.high - along.low, 115, "the length of the hall")
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings, nothing the map lays as ground is
    /// over its paving, nowhere is the paving a tall step over the ground,
    /// and the foot of every part of it, near and far, is in the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let paving = Self.paving()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            guard seen.insert(paving.flatMap { $0 }.map { builder.steadyGround(x: $0.x, z: $0.z) }).inserted else { continue }
            checkPaving(paving, builder)
            checkFeet(builder)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// What lies open to the sky at the foot of its buildings: the gravel,
    /// the gardens, the paths, the ponds and the stone bases.
    private static func paving() -> [[Map3DPoint]] {
        let model = landmark.model(full: true), open: Set = [Map3DPalette.shutterGrey, Map3DPalette.embankment, Map3DPalette.limestoneWarm,
                                                                Map3DPalette.patinaGreen, Map3DPalette.concrete]
        return stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard open.contains(t[0].color), t.allSatisfy({ (-0.55...1.45).contains(surveyed($0)) }) else { return nil }
            let area = (t[1].x - t[0].x) * (t[2].y - t[0].y) - (t[1].y - t[0].y) * (t[2].x - t[0].x)
            return area > 0.5 ? t.map { Map3DPoint($0.x, $0.z, -$0.y) } : nil
        }
    }

    /// Lays the ground and looks down on the paving each metre.
    private func checkPaving(_ paving: [[Map3DPoint]], _ planned: Map3DScene.Builder) {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 160 } })
        let foot = Self.foot(builder), floors = Tops(paving)
        var spots = 0, least = Float.infinity, most = -Float.infinity
        for x in stride(from: Float(-58), through: 58, by: 1) {
            for z in stride(from: Float(-88), through: 88, by: 1) {
                guard let floor = floors.heights(x, z).max(), let top = laid.heights(x, z).max() else { continue }
                spots += 1
                least = min(least, foot + floor - top)
                most = max(most, foot + floor - top)
            }
        }
        print("DECISION-2039 paving over the ground: \(least) m to \(most) m, \(spots) spots")
        XCTAssertGreaterThan(spots, 12_000)
        // What the map lays on the ground is up to 0.21 m over it.
        XCTAssertGreaterThan(least, 0.15, "the ground over its paving")
        // Most at the east gate, whose real street lies 0.9 m higher.
        XCTAssertLessThan(most, 2.05, "its paving a tall step over the ground")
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
                XCTAssertGreaterThan(under, 0.3, "a building in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2039 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThanOrEqual(feet.count, 9)
        }
    }

    /// The streets run past it and none through it: the lane through its
    /// south gate, which the map has up to the gate on either side, ends
    /// clear of the gate's bases. Its own outlines are not drawn again and
    /// nothing else is taken from beside it.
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
        // Low enough to meet what goes along a street: the south gate's
        // eaves are over the lane's ends.
        let low = Set([near, Self.landmark.model(full: false)].flatMap(\.vertices).filter { Self.surveyed($0) < 4 }.map { SIMD2($0.x, $0.y) })
        var streets: [String: Float] = [:]
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                // Beside it, not past its end.
                let run = to - from, length = run.x * run.x + run.z * run.z
                let clear = low.compactMap { point -> Float? in
                    let along = ((point.x - from.x) * run.x + (-point.y - from.z) * run.z) / max(length, 1e-6)
                    return (0...1).contains(along) ? Map3DScene.Builder.distance(Map3DPoint(point.x, 0, -point.y), from, to) : nil
                }.min() ?? .infinity
                streets["\(road.kind)"] = min(streets["\(road.kind)"] ?? .infinity, clear - half)
            }
        }
        print("DECISION-2039 the nearest streets' edges: \(streets)")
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
        print("DECISION-2039 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(stays, 150)
        XCTAssertGreaterThan(neighbour, 0.1)
        // The temple's own outlines go (the map has none of its bell tower,
        // water pavilion and hut), the six neighbours in its box stay.
        XCTAssertEqual(gone.count, 6)
        XCTAssertEqual(kept, 6)
    }

    // MARK: -

    /// The model's foot over the map's datum.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it.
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
        builder.levelGround(under: world.railwaySnapshot())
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
        for (index, v) in model.vertices.enumerated() { parts[root(index), default: []].append(SIMD3(v.x, v.y, surveyed(v))) }
        struct Box { var low: SIMD3<Float>, high: SIMD3<Float>, feet: [SIMD3<Float>] }
        let boxes = parts.values.map { corners in
            let low = corners.reduce(corners[0]) { pointwiseMin($0, $1) }, high = corners.reduce(corners[0]) { pointwiseMax($0, $1) }
            return Box(low: low, high: high, feet: corners.filter { $0.z < low.z + 0.05 })
        }
        // A part that goes down through the gravel (its own box is under
        // everything) and stands on no lower one.
        return boxes.enumerated().filter { index, box in
            box.low.z < -0.5 && !boxes.enumerated().contains { other, b in
                other != index && (b.high.x - b.low.x) * (b.high.y - b.low.y) < 5_000 && b.low.z < box.low.z - 0.001 && b.high.z >= box.low.z - 0.05
                    && b.low.x < box.high.x && b.high.x > box.low.x && b.low.y < box.high.y && b.high.y > box.low.y
            }
        }.map { $0.element.feet.map { SIMD3($0.x, $0.y, $0.z + lift($0.x, $0.y)) } }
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
