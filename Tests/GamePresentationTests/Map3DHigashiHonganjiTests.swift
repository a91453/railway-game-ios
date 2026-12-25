import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2036: Higashi Honganji in Kyoto, the studio's model of its two
/// great halls, its three gates on Karasuma Street and the court between
/// them: as it was passed, where it was surveyed, its court on the slope
/// the map draws there and over the ground everywhere; the streets clear of
/// it, its own outlines gone and the buildings hard against it left.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHigashiHonganjiTests: XCTestCase {
    private static let landmark = Map3DHigashiHonganji.registration
    /// The studio's origin, in the Founder's Hall, from which it measured
    /// everything.
    private static let origin = (latitude: 34.99102, longitude: 135.75846)
    /// The studio's height of a point of the model: the 4 m of its base and
    /// the slope it was laid on taken off again.
    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - lift(v.x, v.y) }
    private static func lift(_ x: Float, _ y: Float) -> Float { 4.89 + 0.006 * x + 0.0045 * y }

    /// The middle of each ridge, as the studio measured it: metres east and
    /// north of its origin and over its datum.
    private static let ridges: [(name: String, east: Float, north: Float, top: Float)] = [
        ("Founder's Hall", 2.60, -1.64, 38.40), ("Amida Hall", -1.93, -81.77, 29.40),
        ("Founder's Hall gate", 88.05, -2.15, 26.85), ("chrysanthemum gate", 91.85, 118.70, 8.87),
    ]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box and the ridges of the two halls, the
    /// great gate and the chrysanthemum gate. It is registered at the middle
    /// of its footprint, 35 m from the studio's origin, and stands where it
    /// would at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 5_590), (false, 2_200)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, Self.surveyed($0)) }
            func reach(_ values: [Float]) throws -> (low: Float, high: Float) { (try XCTUnwrap(values.min()), try XCTUnwrap(values.max())) }
            let east = try reach(corners.map(\.x)), north = try reach(corners.map(\.y)), up = try reach(corners.map(\.z))
            XCTAssertEqual(east.low, -29.80, accuracy: 0.02)
            XCTAssertEqual(east.high, 100.45, accuracy: 0.02)
            XCTAssertEqual(north.low, -124.20, accuracy: 0.02)
            XCTAssertEqual(north.high, 128.00, accuracy: 0.02)
            XCTAssertEqual(up.low, -4, accuracy: 0.02)
            for ridge in Self.ridges {
                let tops = corners.filter { abs($0.x - ridge.east) < 14 && abs($0.y - ridge.north) < 30 && $0.z > ridge.top - 0.05 }
                let across = try reach(tops.map(\.x)), along = try reach(tops.map(\.y))
                XCTAssertEqual((across.low + across.high) / 2, ridge.east, accuracy: 0.02, ridge.name)
                XCTAssertEqual((along.low + along.high) / 2, ridge.north, accuracy: 0.02, ridge.name)
                XCTAssertEqual(try reach(tops.map(\.z)).high, ridge.top, accuracy: 0.02, ridge.name)
            }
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

    /// The model's gravel court, which falls gently from the halls to the
    /// street, and the strip of it under the wall to the north gate.
    private static func paving() -> [[Map3DPoint]] {
        let model = landmark.model(full: true)
        return stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard t[0].color == Map3DPalette.limestoneWarm, t.allSatisfy({ (-0.47...0.42).contains(surveyed($0)) }) else { return nil }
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
        }.filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 190 } })
        let foot = Self.foot(builder), floors = Tops(paving)
        var spots = 0, least = Float.infinity, most = -Float.infinity
        for x in stride(from: Float(-65), through: 65, by: 1) {
            for z in stride(from: Float(-126), through: 126, by: 1) {
                guard let floor = floors.heights(x, z).min(), let top = laid.heights(x, z).max() else { continue }
                spots += 1
                least = min(least, foot + floor - top)
                most = max(most, foot + floor - top)
            }
        }
        print("DECISION-2036 paving over the ground: \(least) m to \(most) m, \(spots) spots")
        XCTAssertGreaterThan(spots, 19_000)
        XCTAssertGreaterThan(least, 0.1, "the ground over its paving")
        XCTAssertLessThan(most, 1, "its paving a tall step over the ground")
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
                XCTAssertGreaterThan(under, 2.5, "a building in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2036 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            // The court's one base carries all of it.
            XCTAssertEqual(feet.count, 1)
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
                // Beside it, not past its end.
                let run = to - from, length = run.x * run.x + run.z * run.z
                let clear = points.compactMap { point -> Float? in
                    let along = ((point.x - from.x) * run.x + (-point.y - from.z) * run.z) / max(length, 1e-6)
                    return (0...1).contains(along) ? Map3DScene.Builder.distance(Map3DPoint(point.x, 0, -point.y), from, to) : nil
                }.min() ?? .infinity
                streets["\(road.kind)"] = min(streets["\(road.kind)"] ?? .infinity, clear - half)
            }
        }
        print("DECISION-2036 the nearest streets' edges: \(streets)")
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
        print("DECISION-2036 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(stays, 150)
        XCTAssertGreaterThan(neighbour, 0.3)
        // The temple's own outlines go (the map has none of the bell tower, the
        // water pavilion and the notice board), the five hard against it stay.
        XCTAssertEqual(gone.count, 13)
        XCTAssertEqual(kept, 5)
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
        // A part that stands on no lower one.
        return boxes.enumerated().filter { index, box in
            box.low.z < 3 && !boxes.enumerated().contains { other, b in
                other != index && b.low.z < box.low.z - 0.001 && b.high.z >= box.low.z - 0.05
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
