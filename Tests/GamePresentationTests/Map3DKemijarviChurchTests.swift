import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2132: Kemijärvi's church and its old bell tower, the studio's
/// model: as it was passed, where it was surveyed, its path, steps and doors
/// over the ground the map draws and every foot down in it, the two real
/// buildings it is made from not drawn again and nothing else taken, the
/// streets and the railway clear of it. (`Map3DLandmarkRegistryTests` holds
/// its hashes, size and budgets.)
final class Map3DKemijarviChurchTests: XCTestCase {
    private static let landmark = Map3DKemijarviChurch.registration
    /// The studio's origin, from which it measured everything, its 0 the
    /// ground at the bell tower.
    private static let origin = (latitude: 66.715450, longitude: 27.439780)
    /// The studio's 0 over the model's foot, at its middle, and how far that
    /// rises a metre east and north.
    private static let floor: Float = 3.59
    private static let slope: (east: Float, north: Float) = (0.008, 0.004)

    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - floor - slope.east * v.x - slope.north * v.y }

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the cross on the church's spire, and
    /// the bell tower's vane 96 m east of that. It is registered at the
    /// middle of its footprint and stands where it would at the studio's
    /// origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "rovaniemi")
        for (full, triangles) in [(true, 4_468), (false, 1_836)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, Self.surveyed($0)) }
            func check(_ values: [Float], _ low: Float, _ high: Float, line: UInt = #line) throws {
                XCTAssertEqual(try XCTUnwrap(values.min()), low, accuracy: 0.02, line: line)
                XCTAssertEqual(try XCTUnwrap(values.max()), high, accuracy: 0.02, line: line)
            }
            try check(corners.map(\.x), -73.83, 67.53)
            try check(corners.map(\.y), -23.22, 19.64)
            try check(corners.map(\.z), -3, 54.10)
            for (east, north, top) in [(Float(-35.305), Float(-6.015), Float(54.10)), (60.45, -1.65, 27.20)] {
                let tip = try XCTUnwrap(corners.filter { abs($0.x - east) < 5 && abs($0.y - north) < 5 }.max { $0.z < $1.z })
                XCTAssertEqual(tip.x, east, accuracy: 0.2)
                XCTAssertEqual(tip.y, north, accuracy: 0.2)
                XCTAssertEqual(tip.z, top, accuracy: 0.02)
            }
        }
    }

    /// The church's windows are lit after dark, near and far, and nothing
    /// else: all upright.
    func testItsWindowsAreLit() {
        for (full, faces) in [(true, 138), (false, 54)] {
            let panes = Self.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertEqual(panes.count, faces * 3)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.01 })
        }
    }

    /// Neither the ground nor the land the map draws on it is over the path,
    /// the steps, the ramps or the thresholds, none of them is a tall step
    /// over it, and every foot, near and far, goes down into it.
    func testItStandsOnTheGround() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let builder = try Self.scene(ground), laid = try Self.laid(builder, ground)
        let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
        let stone: Set = [Map3DPalette.ground, Map3DPalette.shutterGrey, Map3DPalette.concrete, Map3DPalette.portal, Map3DPalette.timber]
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            var spots = 0, least = Float.infinity, most = -Float.infinity, lowest = SIMD2<Float>()
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                guard stone.contains(t[0].color), t[0].nz > 0.7, t.allSatisfy({ Self.surveyed($0) < 2.8 }) else { continue }
                for i in 0...8 {
                    for j in 0...(8 - i) {
                        let u = Float(i) / 8, v = Float(j) / 8, w = 1 - u - v
                        let x = t[0].x * w + t[1].x * u + t[2].x * v, y = t[0].y * w + t[1].y * u + t[2].y * v, z = t[0].z * w + t[1].z * u + t[2].z * v
                        let top = try XCTUnwrap(laid.heights(x, -y).max(), "no ground at \(x), \(y)")
                        spots += 1
                        if foot + z - top < least { (least, lowest) = (foot + z - top, SIMD2(x, y)) }
                        most = max(most, foot + z - top)
                    }
                }
            }
            let feet = model.vertices.filter { Self.surveyed($0) < -2.9 }
            let under = feet.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot - $0.z }
            // The dark base that shows under the church's white walls.
            let walls = model.vertices.filter { $0.color == Map3DPalette.arcade && abs(Self.surveyed($0) - 2.47) < 0.02 }
            let base = walls.map { foot + $0.z - builder.steadyGround(x: $0.x, z: -$0.y) }
            print("DECISION-2132 \(full ? "near" : "far"): \(spots) spots of paving \(least) m (at \(lowest)) to \(most) m over the ground; \(feet.count) feet "
                + "\(under.min() ?? 0) to \(under.max() ?? 0) m in it; the church's base \(base.min() ?? 0) to \(base.max() ?? 0) m out of it")
            XCTAssertGreaterThan(spots, 500)
            XCTAssertGreaterThan(least, 0.02, "the ground over its paving")
            XCTAssertLessThan(most, 2.6)
            XCTAssertGreaterThan(feet.count, 60)
            XCTAssertGreaterThan(try XCTUnwrap(under.min()), 2, "a foot in the air")
            XCTAssertGreaterThan(try XCTUnwrap(base.min()), 0.4, "the ground up its white walls")
            XCTAssertLessThan(try XCTUnwrap(base.max()), 1.4, "the church on a tall base")
        }
    }

    /// Its two outlines (ways 220594337 and 399213988) are not drawn again
    /// and nothing else is taken from beside it; no street runs through it.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        let footprints = try FootprintTiles(data: Data(contentsOf: XCTUnwrap(pack.buildingsFile), options: .alwaysMapped))
        let shift = try Self.shift()
        var builder = try Self.scene(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = try Map3DBaseMap(tiles: BaseMapTiles(data: XCTUnwrap(ground.baseMap)), frame: frame, region: builder.region,
                                   originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2132 the nearest street's edge \(street) m away")
        XCTAssertGreaterThan(street, 0, "on a street")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x + shift.east, -middle.z + shift.north))
                continue
            }
            stays += 1
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        gone.sort { $0.x < $1.x }
        print("DECISION-2132 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 250 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 2, "its own two outlines and no other")
        if gone.count == 2 {
            XCTAssertLessThan(hypot(gone[0].x + 50.5, gone[0].y + 3.8), 6, "the church")
            XCTAssertLessThan(hypot(gone[1].x - 60.8, gone[1].y + 1.6), 3, "the bell tower")
        }
        XCTAssertGreaterThan(stays, 15)
        XCTAssertGreaterThan(neighbour, 20)
    }

    /// The Kemijärvi line, once bought, runs well clear of the box a
    /// landmark keeps track out of, so the church stays.
    @MainActor
    func testTheRailwayRunsClearOfIt() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let half = (x: Double(Self.landmark.size.x) / 2 + 4, y: Double(Self.landmark.size.y) / 2 + 4)
        var nearest = Double.infinity
        for line in try RovaniemiRailwaysTests.railways().lines {
            let points = line.points.map { point in
                let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return SIMD2((at.x - middle.x) / metre, (at.y - middle.y) / metre)
            }
            for (a, b) in zip(points, points.dropFirst()) {
                for step in 0...100 {
                    let p = a + (b - a) * (Double(step) / 100)
                    nearest = min(nearest, hypot(max(0, abs(p.x) - half.x), max(0, abs(p.y) - half.y)))
                }
            }
        }
        print("DECISION-2132 the railway \(nearest) m clear of its box")
        XCTAssertGreaterThan(nearest, 100)
        XCTAssertLessThan(nearest, 3_000, "Kemijärvi's own line")
    }

    // MARK: -

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it. The map's games all begin at one place.
    private static func scene(_ ground: OverseasGround) throws -> Map3DScene.Builder {
        var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "rovaniemi", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        builder.state.water.grid = ground.water
        builder.levelGround(under: GameWorld.newOverseasGame(ground).railwaySnapshot())
        return builder
    }

    /// The ground and the base map's land on it, as the map lays them.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let map = try Map3DBaseMap(tiles: BaseMapTiles(data: XCTUnwrap(ground.baseMap)), frame: frame, region: builder.region,
                                   originX: builder.originX, originY: builder.originY)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in map.areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 200 && abs($0.z) < 200 } })
    }

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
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
                guard v >= -1e-4, w >= -1e-4, v + w <= 1.0002 else { return nil }
                return a.y + (b.y - a.y) * v + (c.y - a.y) * w
            }
        }
    }
}
