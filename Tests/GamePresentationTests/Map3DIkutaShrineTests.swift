import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2073: Ikuta Shrine in Kobe, the studio's model of its whole
/// precinct: as it was passed, where it was surveyed, its paving and every
/// one of its steps over the ground, its pond cut down to the surveyed
/// level in the place of the map's own lake, the foot of every building in
/// the ground, the streets, the neighbours and the real railways clear of it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DIkutaShrineTests: XCTestCase {
    private static let landmark = Map3DIkutaShrine.registration
    /// The studio's origin, in the middle of the court, from which it
    /// measured everything.
    private static let origin = (latitude: 34.6946474, longitude: 135.1907414)
    /// The studio's 0 over the model's foot: how deep its bases go.
    private static let base: Float = 5.2
    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - base }

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the main hall's crossed finials, the
    /// great torii's beam and the row of 22 red ones. It is registered at
    /// the middle of its footprint and stands where it would at the
    /// studio's origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_792), (false, 1_588)] {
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
            try check(corners.map(\.at), east: (-92.68, 51.72), north: (-83.45, 107.91), top: 22.30)
            XCTAssertEqual(try reach(corners.map(\.at.z)).low, -5.2, accuracy: 0.02)
            let dark = corners.filter { $0.color == Map3DPalette.slateRoofTile }.map(\.at)
            try check(dark.filter { $0.z > 12.9 }, east: (full ? -12.69 : -12.94, -4.11), north: full ? (33.60, 38.36) : (33.62, 38.40), top: 13.10)
            try check(dark.filter { $0.z > 5.3 && $0.z < 6.2 && hypot($0.x - 13.2, $0.y + 47.6) < 6 }, east: (7.97, 18.40), north: (-49.22, -45.92), top: 6.11)
            // The row, from its first torii inwards 24° west of north.
            let row = corners.filter { $0.color == Map3DPalette.terracottaTile }.map(\.at).filter { p in
                let x = p.x + 4.99, y = p.y - 72.13, along = (187 * y - 84 * x) / 205, across = (187 * x + 84 * y) / 205
                return along > -0.5 && along < 16.5 && abs(across) < 1.3
            }
            try check(row, east: (-12.44, -3.93), north: (71.57, 86.92), top: 6.65)
            // The offices', the hall's and the tea house's windows are the only
            // glass, near alone.
            XCTAssertEqual(model.vertices.contains { $0.layer != LandmarkMesh.plain }, full)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain || $0.color == Map3DPalette.paneSky })
        }
    }

    /// From each of Kansai's beginnings, neither the ground nor the woods
    /// the map draws on it are over its paving or the treads of its steps,
    /// nowhere is it a tall step over the ground, the pond's water lies as
    /// surveyed with nothing over it, and the foot of every part of it, near
    /// and far, is in the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let paving = Self.paving()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            guard seen.insert(paving.flatMap { $0 }.map { builder.steadyGround(x: $0.x, z: $0.z) }).inserted else { continue }
            let laid = try Self.laid(builder, ground)
            checkPaving(paving, laid, builder)
            try checkPond(laid, builder)
            checkFeet(builder)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The model's paving, its approach, court and steps, seen from above.
    private static func paving() -> [[Map3DPoint]] {
        let model = landmark.model(full: true), stone: Set = [Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.platform, Map3DPalette.portal]
        return stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard stone.contains(t[0].color), t.allSatisfy({ surveyed($0) < 3.5 }) else { return nil }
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
        var spots = 0, least = Float.infinity, most = -Float.infinity, levels = Set<Int>()
        for x in stride(from: Float(-73), through: 73, by: 0.25) {
            for z in stride(from: Float(-97), through: 97, by: 0.25) {
                guard let floor = floors.heights(x, z).max() else { continue }
                spots += 1
                levels.insert(Int(((floor - Self.base) * 100).rounded()))
                guard let top = laid.heights(x, z).max() else {
                    XCTFail("no ground under the paving at \(x), \(-z)")
                    continue
                }
                least = min(least, foot + floor - top)
                most = max(most, foot + floor - top)
            }
        }
        print("DECISION-2073 paving over the ground: \(least) m to \(most) m, \(spots) spots")
        XCTAssertGreaterThan(spots, 20_000)
        XCTAssertGreaterThan(least, 0.05, "the ground over its paving")
        XCTAssertLessThan(most, 2.0, "its paving a tall step over the ground")
        let gate = (1...7).map { -125 + 14 * $0 }, hall = (1...7).map { 15 * $0 }, wings = (1...7).map { 14 * $0 }, inari = (1...15).map { 190 + 10 * $0 }
        for tread in gate + hall + wings + inari {
            XCTAssertTrue(levels.contains(tread), "no step at \(tread) cm")
        }
    }

    /// The pond is one level sheet at the height the studio surveyed, a
    /// hand's breadth over the model's own, from bank to bank round the
    /// island.
    private func checkPond(_ laid: Tops, _ builder: Map3DScene.Builder) throws {
        let level = Self.foot(builder) + Map3DIkutaShrine.water
        XCTAssertEqual(Map3DIkutaShrine.water - Self.base, 0.25, accuracy: 0.11, "not the surveyed level")
        for full in [true, false] {
            let own = Self.landmark.model(full: full).vertices.filter { $0.color == Map3DPalette.water }.map(\.z).max()
            XCTAssertGreaterThan(Map3DIkutaShrine.water, try XCTUnwrap(own) + 0.05, "the model's own sheet in the same plane")
        }
        let banks = try XCTUnwrap(builder.state.terraces.walls[Self.landmark.id])
        let sheet = stride(from: 0, to: banks.indices.count - 2, by: 3).map { at in (0..<3).map { banks.vertices[Int(banks.indices[at + $0])] } }
            .filter { $0[0].layer == Map3DVertex.water }
        XCTAssertTrue(sheet.allSatisfy { $0.allSatisfy { abs($0.y - level) < 0.01 && $0.ny > 0.99 } })
        let water = Tops(sheet.map { $0.map { Map3DPoint($0.x, $0.y, $0.z) } })
        var spots = 0, deepest: Float = 0
        for x in stride(from: Float(-53), through: -15, by: 0.5) {
            for y in stride(from: Float(-14), through: 28, by: 0.5) where Map3DIkutaShrine.pond.contains(where: { $0.holds(x: x, y: y) }) {
                spots += 1
                XCTAssertFalse(water.heights(x, -y).isEmpty, "no water at \(x), \(y)")
                XCTAssertTrue(laid.heights(x, -y).isEmpty, "ground over the water at \(x), \(y)")
                deepest = max(deepest, builder.steadyGround(x: x, z: -y) - level)
            }
        }
        print("DECISION-2073 the pond: \(spots) spots, up to \(deepest) m under the ground, \(banks.triangleCount) triangles of banks and water")
        XCTAssertGreaterThan(spots, 3_000)
        XCTAssertGreaterThan(deepest, 1)
        XCTAssertLessThan(banks.triangleCount, 1_200)
        // The island stands out of it.
        XCTAssertTrue(water.heights(-38, -20).isEmpty)
        XCTAssertFalse(laid.heights(-38, -20).isEmpty)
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
        XCTAssertEqual(builder.state.terraces.ponds.count, Map3DIkutaShrine.pond.count)
        XCTAssertEqual(sunk.areas.count, map.areas.count)
        let changed = map.areas.indices.filter { map.areas[$0].isLake != sunk.areas[$0].isLake }
        XCTAssertEqual(changed.count, 1)
        let lake = sunk.areas[try XCTUnwrap(changed.first)]
        XCTAssertEqual(lake.rings.count, 2, "the shore and the island's")
        for p in lake.rings.joined() {
            XCTAssertTrue(Map3DIkutaShrine.pond.contains { terrace in
                terrace.ring.contains { hypot($0.x - Float(p.x), $0.y + Float(p.z)) < 0.1 }
            }, "the lake's shore at \(p.x), \(-p.z)")
        }
        // Laid, only a thread of it is left at the banks.
        builder.target = .near
        var taken = Set<Map3DScene.ChunkKey>()
        builder.addArea(lake, taking: &taken)
        let left = builder.nearMeshes.values.reduce(Float(0)) { sum, mesh in
            sum + stride(from: 0, to: mesh.indices.count - 2, by: 3).reduce(Float(0)) { total, at in
                let t = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
                return total + abs((t[1].x - t[0].x) * (t[2].z - t[0].z) - (t[1].z - t[0].z) * (t[2].x - t[0].x)) / 2
            }
        }
        print("DECISION-2073 \(left) m² of the map's own lake left")
        XCTAssertLessThan(left, 5)
        XCTAssertTrue(builder.state.baseMap.lakeCells.isEmpty, "ducks over the pond")
        XCTAssertTrue(builder.isOverWater(Map3DPoint(-30, 0, -5)), "nothing keeps off the pond")
    }

    /// The lowest corners of each part standing in the ground, or under the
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
                XCTAssertGreaterThan(under, 1, "a building in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2073 \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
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
        print("DECISION-2073 the nearest streets' edges: \(streets)")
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
        print("DECISION-2073 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(standing.count) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(standing.count, 150)
        XCTAssertGreaterThan(neighbour, 0.3)
        // Of the shrine's own 40 outlines the map has 15, and one part more
        // of its halls; all go, and with its two `keeps` no neighbour does.
        XCTAssertEqual(gone.count, 16)
        XCTAssertTrue(gone.allSatisfy { Self.withinPrecinct($0) }, "a neighbour gone")
        XCTAssertFalse(standing.contains { Self.withinPrecinct($0) }, "one of its own drawn as well")
    }

    /// The real lines for sale that pass it (JR's Kobe Line and Hanshin's
    /// Main Line into Sannomiya) run well clear of the box a landmark keeps
    /// track out of, so buying one does not take the shrine away.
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
        print("DECISION-2073 the real lines clear of its box: \(nearest)")
        XCTAssertGreaterThan(try XCTUnwrap(nearest.values.min()), 100)
        XCTAssertEqual(Set(nearest.filter { $0.value < 1_000 }.keys), ["jrwest|A", "hanshin|HS"])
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

    /// The precinct's edge (way 677780046), metres from the landmark's middle.
    private static let precinct: [(x: Float, y: Float)] = [
        (3.9, 101.8), (8.1, 101.0), (35.3, 45.9), (43.8, 38.9), (75.3, -79.8), (49.8, -86.9),
        (51.9, -94.8), (13.0, -99.7), (7.7, -96.3), (-7.1, -71.6), (-81.0, 51.4),
    ]

    /// Whether a place, metres from the landmark's middle, is in the precinct.
    private static func withinPrecinct(_ p: SIMD2<Float>) -> Bool {
        inside(p.x, p.y, precinct.map { Map3DPoint($0.x, 0, -$0.y) })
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
