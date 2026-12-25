import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2053: Minatogawa Shrine in Kobe, the studio's model of its
/// whole precinct: as it was passed, where it was surveyed, its paving and
/// its three flights of steps over the ground everywhere, the foot of every
/// building and wall in it, the streets, the neighbours and the real railway
/// clear of it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DMinatogawaShrineTests: XCTestCase {
    private static let landmark = Map3DMinatogawaShrine.registration
    /// The studio's origin, on the middle of the approach, from which it
    /// measured everything.
    private static let origin = (latitude: 34.6813599, longitude: 135.1757060)
    /// The studio's 0 over the model's foot: how deep its bases go.
    private static let base: Float = 4
    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - base }

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the main hall's roof, the great
    /// torii and the twelve red ones. It is registered at the middle of its
    /// footprint and stands where it would at the studio's origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_598), (false, 1_500)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { (at: SIMD3($0.x + shift.east, $0.y + shift.north, Self.surveyed($0)), color: $0.color) }
            func reach(_ values: [Float]) throws -> (low: Float, high: Float) { (try XCTUnwrap(values.min()), try XCTUnwrap(values.max())) }
            func check(_ points: [SIMD3<Float>], east: (Float, Float), north: (Float, Float), top: Float, line: UInt = #line) throws {
                let x = try reach(points.map(\.x)), y = try reach(points.map(\.y))
                for (found, wanted) in [(x.low, east.0), (x.high, east.1), (y.low, north.0), (y.high, north.1), (try reach(points.map(\.z)).high, top)] {
                    XCTAssertEqual(found, wanted, accuracy: 0.02, line: line)
                }
            }
            try check(corners.map(\.at), east: (-87.64, 92.54), north: (-101.13, 100.62), top: 13.66)
            XCTAssertEqual(try reach(corners.map(\.at.z)).low, -4, accuracy: 0.02)
            // The crossed finials at the back of the main hall's roof.
            let finials = corners.filter { $0.at.z > 13.6 }.map(\.at)
            let across = try reach(finials.map(\.x)), along = try reach(finials.map(\.y))
            XCTAssertEqual((across.low + across.high) / 2, -40.82, accuracy: 0.02)
            XCTAssertEqual((along.low + along.high) / 2, 54.43, accuracy: 0.02)
            // The great torii's beam across the approach.
            let beam = corners.filter { $0.color == Map3DPalette.tankSteel && $0.at.z > 7.85 && hypot($0.at.x - 11.4, $0.at.y + 15.2) < 7 }.map(\.at)
            try check(beam, east: (6.88, 15.92), north: (-18.59, -11.81), top: 7.87)
            let red = corners.filter { $0.color == Map3DPalette.terracottaTile }.map(\.at)
            try check(red, east: full ? (27.57, 48.47) : (27.53, 48.51), north: full ? (-25.28, -8.94) : (-25.31, -8.91), top: 2.10)
            // The offices' and the hall's windows are the only glass, near
            // alone.
            XCTAssertEqual(model.vertices.contains { $0.layer != LandmarkMesh.plain }, full)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain || $0.color == Map3DPalette.paneSky })
        }
    }

    /// From each of Kansai's beginnings, neither the ground nor the woods
    /// the map draws on it are over its paving or the treads of its three
    /// flights of steps, nowhere is it a tall step over the ground, and the
    /// foot of every part of it, near and far, is in the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let paving = Self.paving()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            guard seen.insert(paving.flatMap { $0 }.map { builder.steadyGround(x: $0.x, z: $0.z) }).inserted else { continue }
            checkPaving(paving, try Self.laid(builder, ground), builder)
            checkFeet(builder)
            let walls = try XCTUnwrap(builder.state.terraces.walls[Self.landmark.id])
            print("DECISION-2053 \(walls.triangleCount) triangles of kerbs and beds")
            XCTAssertLessThan(walls.triangleCount, 1_000)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The model's paving, the 4, 6 and 8 steps with it, seen from above.
    private static func paving() -> [[Map3DPoint]] {
        let model = landmark.model(full: true), stone: Set = [Map3DPalette.limestoneWarm, Map3DPalette.terrazzo]
        return stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard stone.contains(t[0].color), t.allSatisfy({ surveyed($0) < 3.1 }) else { return nil }
            let area = (t[1].x - t[0].x) * (t[2].y - t[0].y) - (t[1].y - t[0].y) * (t[2].x - t[0].x)
            return area > 0.5 ? t.map { Map3DPoint($0.x, $0.z, -$0.y) } : nil
        }
    }

    /// The ground as the map lays it round the landmark, its terraces cut,
    /// and the base map's land on it.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in map.areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 160 && abs($0.z) < 170 } })
    }

    /// Looks down on the paving each quarter metre.
    private func checkPaving(_ paving: [[Map3DPoint]], _ laid: Tops, _ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder), floors = Tops(paving)
        var spots = 0, open = 0, least = Float.infinity, most = -Float.infinity, levels = Set<Int>()
        for x in stride(from: Float(-91), through: 91, by: 0.25) {
            for z in stride(from: Float(-101), through: 101, by: 0.25) {
                guard let floor = floors.heights(x, z).max() else { continue }
                spots += 1
                levels.insert(Int(((floor - Self.base) * 100).rounded()))
                // Cut away: nothing over it at all.
                guard let top = laid.heights(x, z).max() else { open += 1; continue }
                least = min(least, foot + floor - top)
                most = max(most, foot + floor - top)
            }
        }
        print("DECISION-2053 paving over the ground: \(least) m to \(most) m, \(spots) spots, \(open) over a cut")
        XCTAssertGreaterThan(spots, 20_000)
        XCTAssertGreaterThan(open, 4_000, "the court before the hall not cut out of the ground")
        XCTAssertGreaterThan(least, 0.05, "the ground over its paving")
        XCTAssertLessThan(most, 1.6, "its paving a tall step over the ground")
        for tread in [-139, -123, -107, 55, 72, 89, 106, 123, 192, 208, 224, 240, 256, 272, 288] {
            XCTAssertTrue(levels.contains(tread), "no step at \(tread) cm")
        }
    }

    /// The lowest corners of each part standing in the ground, not over it.
    private func checkFeet(_ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder)
        for full in [true, false] {
            let feet = Self.feet(Self.landmark.model(full: full))
            var least = Float.infinity
            for part in feet {
                let under = part.map { corner -> Float in
                    let floors = Self.landmark.terraces.filter { $0.holds(x: corner.x, y: corner.y) }.map { $0.floor(x: corner.x, y: corner.y) }
                    return min(builder.steadyGround(x: corner.x, z: -corner.y) - foot, floors.min() ?? .infinity) - corner.z
                }.min() ?? 0
                least = min(least, under)
                XCTAssertGreaterThan(under, 0.9, "a building in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2053 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThanOrEqual(feet.count, 25)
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
        print("DECISION-2053 the nearest streets' edges: \(streets)")
        XCTAssertGreaterThan(try XCTUnwrap(streets.values.min()), 0, "a street through it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], standing: [SIMD2<Float>] = [], neighbour = Float.infinity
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
            standing.append(SIMD2(middle.x, -middle.z))
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2053 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(standing.count) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(standing.count, 150)
        XCTAssertGreaterThan(neighbour, 0.3)
        // Of the shrine's own 32 outlines the map has these 19, and all go;
        // no neighbour does, so it needs no `keeps`.
        XCTAssertEqual(gone.count, 19)
        XCTAssertTrue(gone.allSatisfy { Self.withinPrecinct($0) }, "a neighbour gone")
        XCTAssertFalse(standing.contains { Self.withinPrecinct($0) }, "one of its own drawn as well")
    }

    /// The one real line for sale that passes it (JR's Kobe Line; Kobe
    /// Station is 330 m away) runs well clear of the box a landmark keeps track out
    /// of, so buying it does not take the shrine away.
    @MainActor
    func testTheRealLinesRunClearOfIt() throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get())))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let half = (x: Double(Self.landmark.size.x) / 2 + 4, y: Double(Self.landmark.size.y) / 2 + 4)
        var nearest: [String: Double] = [:]
        for line in try KansaiRailwaysTests.railways().lines {
            let points = line.points.map { point in
                let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return SIMD2((at.x - middle.x) / metre, (at.y - middle.y) / metre)
            }
            for (a, b) in zip(points, points.dropFirst()) where min((a * a).sum(), (b * b).sum()) < 4_000 * 4_000 {
                for step in 0...100 {
                    let p = a + (b - a) * (Double(step) / 100)
                    let clear = hypot(max(0, abs(p.x) - half.x), max(0, abs(p.y) - half.y))
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, clear)
                }
            }
        }
        print("DECISION-2053 the real lines clear of its box: \(nearest)")
        let kobe = try XCTUnwrap(nearest["jrwest|A"])
        XCTAssertGreaterThan(kobe, 100)
        XCTAssertLessThan(kobe, 200)
        XCTAssertEqual(nearest.filter { $0.value < 1_000 }.count, 1)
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
        for (index, v) in model.vertices.enumerated() { parts[root(index), default: []].append(SIMD3(v.x, v.y, surveyed(v))) }
        struct Box { var low: SIMD3<Float>, high: SIMD3<Float>, feet: [SIMD3<Float>] }
        let boxes = parts.values.map { corners in
            let low = corners.reduce(corners[0]) { pointwiseMin($0, $1) }, high = corners.reduce(corners[0]) { pointwiseMax($0, $1) }
            return Box(low: low, high: high, feet: corners.filter { $0.z < low.z + 0.05 })
        }
        // A part that stands on no lower one.
        return boxes.enumerated().filter { index, box in
            box.low.z < 1 && !boxes.enumerated().contains { other, b in
                other != index && b.low.z < box.low.z - 0.001 && b.high.z >= box.low.z - 0.05
                    && b.low.x < box.high.x && b.high.x > box.low.x && b.low.y < box.high.y && b.high.y > box.low.y
            }
        }.map { $0.element.feet.map { SIMD3($0.x, $0.y, $0.z + base) } }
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

    /// Whether a place, metres from the landmark's middle, is in the
    /// precinct, whose approach runs 3 west for each 4 north.
    private static func withinPrecinct(_ p: SIMD2<Float>) -> Bool {
        let along = 0.8 * p.y - 0.6 * p.x, across = 0.8 * p.x + 0.6 * p.y
        return (-96...105).contains(along) && abs(across) < 60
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
