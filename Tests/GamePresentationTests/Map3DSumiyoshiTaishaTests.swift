import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2041: Sumiyoshi Taisha in Osaka, the studio's model of its way
/// in from the arched bridge to the four main halls: as it was passed, where
/// it was surveyed, its paving over the ground everywhere, the bridge over
/// the sacred pond that lies lower than the ground round it, the streets
/// clear of it and the real buildings round it left as they were.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DSumiyoshiTaishaTests: XCTestCase {
    private static let landmark = Map3DSumiyoshiTaisha.registration
    /// The studio's origin, in the first hall, from which it measured
    /// everything.
    private static let origin = (latitude: 34.61239, longitude: 135.49376)
    /// The studio's 0 over the model's foot: how deep its bases go.
    private static let base: Float = 8
    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - base }

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the four halls' ridges and the
    /// middle of the bridge. It is registered at the middle of its
    /// footprint, 64 m from the first hall, and stands where it would at
    /// that hall.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles, crown) in [(true, 4_796, Float(0.61)), (false, 1_952, 0.73)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { (at: SIMD3($0.x + shift.east, $0.y + shift.north, Self.surveyed($0)), color: $0.color) }
            func reach(_ values: [Float]) throws -> (low: Float, high: Float) { (try XCTUnwrap(values.min()), try XCTUnwrap(values.max())) }
            let east = try reach(corners.map(\.at.x)), north = try reach(corners.map(\.at.y)), up = try reach(corners.map(\.at.z))
            XCTAssertEqual(east.low, -153.54, accuracy: 0.02)
            XCTAssertEqual(east.high, 24.56, accuracy: 0.02)
            XCTAssertEqual(north.low, -30.30, accuracy: 0.02)
            XCTAssertEqual(north.high, 32.72, accuracy: 0.02)
            XCTAssertEqual(up.low, -8, accuracy: 0.02)
            // The four halls' ridges, the first to the third from east to
            // west and the fourth south of the third.
            for (x, y, top) in [(Float(9.75), Float(0.45), Float(11.84)), (-33.88, 4.30, 11.81), (-64.83, 6.97, 11.62), (-64.53, -7.36, 11.38)] {
                let ridge = corners.filter { $0.color == Map3DPalette.signBracket && $0.at.z > 8.2 && abs($0.at.x - x) < 7 && abs($0.at.y - y) < 3 }.map(\.at)
                let along = try reach(ridge.map(\.x)), across = try reach(ridge.map(\.y))
                XCTAssertEqual((along.low + along.high) / 2, x, accuracy: 0.02)
                XCTAssertEqual((across.low + across.high) / 2, y, accuracy: 0.02)
                XCTAssertEqual(try reach(ridge.map(\.z)).high, top, accuracy: 0.02)
            }
            let deck = corners.filter { $0.color == Map3DPalette.timber && $0.at.x < -125 }.map(\.at)
            let highest = try reach(deck.map(\.z)).high, middle = deck.filter { $0.z > highest - 0.02 }
            XCTAssertEqual(highest, crown, accuracy: 0.02)
            let along = try reach(middle.map(\.x)), across = try reach(middle.map(\.y))
            XCTAssertEqual((along.low + along.high) / 2, -139.80, accuracy: 0.02)
            XCTAssertEqual((across.low + across.high) / 2, 13.21, accuracy: 0.02)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings, nothing the map lays as ground is
    /// over its paving, nowhere is the paving a tall step over the ground,
    /// the pond's water lies as surveyed with nothing over it, and the foot
    /// of every part of it, near and far, is in the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let paving = Self.paving()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            guard seen.insert(paving.flatMap { $0 }.map { builder.steadyGround(x: $0.x, z: $0.z) }).inserted else { continue }
            let laid = Self.laid(builder)
            checkPaving(paving, laid, builder)
            try checkPond(laid, builder)
            checkFeet(builder)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The model's paving: the sand, the platform of the torii and the steps
    /// down from it, the approach and the bridge's west end.
    private static func paving() -> [[Map3DPoint]] {
        let model = landmark.model(full: true), stone: Set = [Map3DPalette.plaza, Map3DPalette.limestoneWarm]
        return stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard stone.contains(t[0].color), t.allSatisfy({ surveyed($0) < 0.2 }) else { return nil }
            let area = (t[1].x - t[0].x) * (t[2].y - t[0].y) - (t[1].y - t[0].y) * (t[2].x - t[0].x)
            return area > 0.5 ? t.map { Map3DPoint($0.x, $0.z, -$0.y) } : nil
        }
    }

    /// The ground as the map lays it round the landmark, its terraces cut.
    private static func laid(_ planned: Map3DScene.Builder) -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 190 && abs($0.z) < 160 } })
    }

    /// Looks down on the paving each half metre.
    private func checkPaving(_ paving: [[Map3DPoint]], _ laid: Tops, _ builder: Map3DScene.Builder) {
        let foot = Self.foot(builder), floors = Tops(paving)
        var spots = 0, open = 0, least = Float.infinity, most = -Float.infinity
        for x in stride(from: Float(-89.2), through: 89.2, by: 0.5) {
            for z in stride(from: Float(-31.6), through: 31.6, by: 0.5) {
                guard let floor = floors.heights(x, z).max() else { continue }
                spots += 1
                // Cut away: nothing over it at all.
                guard let top = laid.heights(x, z).max() else { open += 1; continue }
                least = min(least, foot + floor - top)
                most = max(most, foot + floor - top)
            }
        }
        print("DECISION-2041 paving over the ground: \(least) m to \(most) m, \(spots) spots, \(open) over a cut")
        XCTAssertGreaterThan(spots, 16_000)
        XCTAssertGreaterThan(open, 600, "the approach not cut out of the ground")
        XCTAssertGreaterThan(least, 0.1, "the ground over its paving")
        XCTAssertLessThan(most, 1.4, "its paving a tall step over the ground")
    }

    /// The pond is one level sheet at 1.57 m over the sea by the studio's
    /// survey, 4.82 m under its 0, from bank to bank; the bridge's piers
    /// stand in it and its deck clears it; the base map's own lake is not
    /// laid over it.
    private func checkPond(_ laid: Tops, _ builder: Map3DScene.Builder) throws {
        let foot = Self.foot(builder), level = foot + Self.base - 4.82
        let banks = try XCTUnwrap(builder.state.terraces.walls[Self.landmark.id])
        let sheet = stride(from: 0, to: banks.indices.count - 2, by: 3).map { at in (0..<3).map { banks.vertices[Int(banks.indices[at + $0])] } }
            .filter { $0[0].layer == Map3DVertex.water }
        XCTAssertTrue(sheet.allSatisfy { $0.allSatisfy { abs($0.y - level) < 0.01 && $0.ny > 0.99 } })
        let water = Tops(sheet.map { $0.map { Map3DPoint($0.x, $0.y, $0.z) } })
        var spots = 0
        for x in stride(from: Float(-101), through: -47, by: 1) {
            for y in stride(from: Float(-60), through: 90, by: 1) where Map3DSumiyoshiTaisha.pond.contains(where: { $0.holds(x: x, y: y) }) {
                spots += 1
                XCTAssertFalse(water.heights(x, -y).isEmpty, "no water at \(x), \(y)")
                XCTAssertTrue(laid.heights(x, -y).isEmpty, "ground over the water at \(x), \(y)")
            }
        }
        print("DECISION-2041 the pond: \(spots) spots, \(level) m over the map's datum, \(banks.triangleCount) triangles of banks and water")
        XCTAssertGreaterThan(spots, 2_200)
        XCTAssertLessThan(banks.triangleCount, 1_200)
        // The six rows of piers.
        let piers = Self.landmark.model(full: true).vertices.filter { $0.color == Map3DPalette.ballast && $0.z < 0.01 && $0.x < -67.5 && $0.x > -83.2 && abs($0.y - 12) < 4 }
        XCTAssertGreaterThanOrEqual(piers.count, 48)
        XCTAssertTrue(piers.allSatisfy { !water.heights($0.x, -$0.y).isEmpty }, "a pier on the bank")
    }

    /// The base map's lake there is cut away with the ground, all of it,
    /// and is no lake to swim on; the others stay.
    func testItsPondStandsInTheLakesPlace() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let sunk = map.sinkingLakes(in: builder.state.terraces.ponds)
        XCTAssertEqual(builder.state.terraces.ponds.count, Map3DSumiyoshiTaisha.pond.count)
        XCTAssertEqual(sunk.areas.count, map.areas.count)
        XCTAssertEqual(map.sinkingLakes(in: []).areas.filter(\.isLake).count, map.areas.filter(\.isLake).count)
        let changed = map.areas.indices.filter { map.areas[$0].isLake != sunk.areas[$0].isLake }
        XCTAssertEqual(changed.count, 1)
        let lake = sunk.areas[try XCTUnwrap(changed.first)]
        for p in lake.rings[0] {
            let near = Map3DSumiyoshiTaisha.pond.map { Self.distance(Float(p.x), -Float(p.z), to: $0) }.min() ?? .infinity
            XCTAssertLessThan(near, 0.1, "the lake's shore at \(p.x), \(-p.z)")
        }
        // Laid, only a thread of it is left, behind the banks' stones.
        builder.target = .near
        var taken = Set<Map3DScene.ChunkKey>()
        builder.addArea(lake, taking: &taken)
        let left = builder.nearMeshes.values.reduce(Float(0)) { sum, mesh in
            sum + stride(from: 0, to: mesh.indices.count - 2, by: 3).reduce(Float(0)) { total, at in
                let t = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
                return total + abs((t[1].x - t[0].x) * (t[2].z - t[0].z) - (t[1].z - t[0].z) * (t[2].x - t[0].x)) / 2
            }
        }
        print("DECISION-2041 \(left) m² of the map's own lake left")
        XCTAssertLessThan(left, 10)
        XCTAssertTrue(builder.state.baseMap.lakeCells.isEmpty, "ducks over the pond")
        XCTAssertTrue(builder.isOverWater(Map3DPoint(-75, 0, -30)), "nothing keeps off the pond")
    }

    /// The lowest corners of each part standing in the ground or under the
    /// pond's water, not over them.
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
                XCTAssertGreaterThan(under, 1.5, "a building in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2041 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertGreaterThanOrEqual(feet.count, 15)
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
        print("DECISION-2041 the nearest streets' edges: \(streets)")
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
        print("DECISION-2041 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(stays, 150)
        XCTAssertGreaterThan(neighbour, 0.3)
        // Only the four main halls' outlines go (the map has none of the
        // gates and walls); the shrine's other buildings stay.
        XCTAssertEqual(gone.count, 4)
        XCTAssertEqual(kept, 6)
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

    /// How far (`x`, `y`) is from `terrace`, 0 on it.
    private static func distance(_ x: Float, _ y: Float, to terrace: Map3DLandmarkTerrace) -> Float {
        if terrace.holds(x: x, y: y) { return 0 }
        let ring = terrace.ring.map { Map3DPoint($0.x, 0, -$0.y) }
        return ring.indices.map { Map3DScene.Builder.distance(Map3DPoint(x, 0, -y), ring[$0], ring[($0 + 1) % ring.count]) }.min() ?? .infinity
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
