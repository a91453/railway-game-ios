import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2025: the Great Buddha Hall of Todaiji in Nara, the studio's
/// model of the hall and the approach before it: as it was passed, where it
/// was surveyed; level on a slope that climbs 3 m across it, its terrace,
/// steps and approach open to the sky (the map's ground cut away where it
/// lay over them) and none of it in the air; the streets clear of it and the
/// cloisters beside it left as they were.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DTodaijiDaibutsudenTests: XCTestCase {
    private static let landmark = Map3DTodaijiDaibutsuden.registration
    /// The studio's origin, the middle of the hall, from which it measured
    /// everything, and its datum there over the model's foot: the ground at
    /// the foot of the front steps.
    private static let origin = (latitude: 34.6889931, longitude: 135.8398732)
    private static let datum: Float = 1.6

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the golden ridge ends either side of
    /// the hall's middle and the lantern on the approach. It is registered
    /// at the middle of its footprint, 17 m from the hall's, and stands
    /// where it would at that.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 4_800), (false, 1_856)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            func reach(_ values: [Float]) throws -> (low: Float, high: Float) { (try XCTUnwrap(values.min()), try XCTUnwrap(values.max())) }
            let east = try reach(corners.map(\.x)), north = try reach(corners.map(\.y)), up = try reach(corners.map(\.z))
            XCTAssertEqual(east.low, -36.65, accuracy: 0.02)
            XCTAssertEqual(east.high, 36.65, accuracy: 0.02)
            XCTAssertEqual(north.low, -67, accuracy: 0.02)
            XCTAssertEqual(north.high, 32.60, accuracy: 0.02)
            XCTAssertEqual(up.low, -1.6, accuracy: 0.011)
            XCTAssertEqual(up.high, 50.60, accuracy: 0.011, "the golden ridge ends")
            let ends = corners.filter { $0.z > 50.58 }
            let across = try reach(ends.map(\.x)), along = try reach(ends.map(\.y))
            XCTAssertEqual(across.low, -8.70, accuracy: 0.02)
            XCTAssertEqual(across.high, 8.70, accuracy: 0.02)
            XCTAssertEqual((along.low + along.high) / 2, 0, accuracy: 0.02)
            // The lantern's jewel, 56.1 m before the hall's middle.
            let jewel = corners.filter { abs($0.x) < 2 && abs($0.y + 56.1) < 2 }
            XCTAssertEqual(try reach(jewel.map(\.z)).high, full ? 4.80 : 4.62, accuracy: 0.011)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings, its datum is on the ground at the
    /// foot of the front steps, nothing the map lays as ground is over its
    /// terrace, steps or approach, and the foot of every part of it, near
    /// and far, is in the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let heights = Self.landmark.terraces.flatMap(\.ring).map { builder.steadyGround(x: $0.x, z: -$0.y) }
            guard seen.insert(heights).inserted else { continue }
            XCTAssertEqual(builder.state.terraces.stands[Self.landmark.id], true)
            // The hall's middle is 17.20 m north of where it is registered,
            // the foot of its steps 36.50 m south of the hall's middle.
            let datum = Self.foot(builder) + Self.datum
            let steps = builder.steadyGround(x: 0, z: 19.30), middle = builder.steadyGround(x: 0, z: -17.20)
            print("DECISION-2025 over the datum: the ground at the steps \(steps - datum) m, at the hall's middle \(middle - datum) m, at its corners \(heights.prefix(4).map { $0 - datum })")
            XCTAssertEqual(steps, datum, accuracy: 0.02, "the ground at the foot of the front steps")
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
        }.filter { $0.contains { abs($0.x) < 90 && abs($0.z) < 90 } })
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
            print("DECISION-2025 terrace \(index): the ground \(uncut) m over its paving at most before the cut, \(most) m after, \(bare) of \(here) bare")
            XCTAssertLessThan(most, -0.42, "the ground, or the land laid 0.42 m over it, over terrace \(index)")
            XCTAssertLessThan(Float(bare), Float(here) * 0.05, "terrace \(index) is not the model's paving")
        }
        XCTAssertGreaterThan(spots, 15_000)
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
                XCTAssertGreaterThan(under, 0.25, "a part of it in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2025 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThanOrEqual(feet.count, 4)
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
        print("DECISION-2025 the nearest streets' edges: \(streets)")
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
            func off(_ point: SIMD2<Float>) -> Float {
                zip(ring, ring.dropFirst() + ring.prefix(1)).map { Map3DScene.Builder.distance(Map3DPoint(point.x, 0, -point.y), $0, $1) }.min() ?? .infinity
            }
            // The cloisters come up to the hall: the pack's outlines, on its
            // coarser grid, reach 5 cm under the tips of its eaves.
            let joins = Self.landmark.keeps.contains { Self.inside($0.east, $0.north, ring) }
            if joins { kept += 1 }
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) && off($0) > (joins ? 0.1 : 0) }, "in the building at \(middle.x), \(-middle.z)")
            if !joins { neighbour = min(neighbour, points.map(off).min() ?? .infinity) }
        }
        print("DECISION-2025 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest beside the cloisters \(neighbour) m away")
        XCTAssertGreaterThanOrEqual(stays, 24)
        XCTAssertGreaterThan(neighbour, 5)
        // The hall's own outline goes, the cloisters on either side stay.
        XCTAssertEqual(gone.count, 1)
        XCTAssertEqual(kept, 2)
        let walls = try XCTUnwrap(builder.state.terraces.walls[id])
        print("DECISION-2025 \(walls.triangleCount) triangles of walls, \(builder.state.terraces.cuts.pieces.count) cuts")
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
