import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2147: the heart of the Santa Claus village on the Arctic Circle,
/// the studio's fifteen buildings and plaza in place of decision 907's: as
/// it was passed, where it was surveyed, the white line of the Circle, the
/// steps and the doors over the ground the map draws and every foot in it,
/// its buildings' own outlines not drawn again and nothing else taken, the
/// streets clear of it, and the plaza's tree and reindeer clear of it too.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DRovaniemiArcticVillageTests: XCTestCase {
    private static let landmark = Map3DRovaniemiArcticVillage.registration
    /// The studio's origin, from which it measured everything: the plaza's
    /// middle, its 0 the ground there, 163.261 m (N2000).
    private static let origin = (latitude: 66.543660, longitude: 25.846980)
    /// The studio's 0 over the model's foot.
    private static let floor: Float = 4
    /// The Arctic Circle's line over the plaza, metres from the studio's
    /// origin: where it starts, its way, and how far the two stretches of
    /// white stone, either side of the stone tower, run along it.
    private static let line = (start: SIMD2<Float>(-53.11, -0.20), way: SIMD2<Float>(0.93433, -0.35641), west: Float(0.3)...32.9, east: Float(34.1)...66.2)

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the round hall's tip, and the
    /// office tower's white needle. It is registered at the middle of its
    /// footprint and stands where it would at the studio's origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration("rovaniemi-arctic-village")?.map, "rovaniemi")
        for (full, triangles) in [(true, 8_494), (false, 3_496)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.floor) }
            func check(_ values: [Float], _ low: Float, _ high: Float, line: UInt = #line) throws {
                XCTAssertEqual(try XCTUnwrap(values.min()), low, accuracy: 0.02, line: line)
                XCTAssertEqual(try XCTUnwrap(values.max()), high, accuracy: 0.02, line: line)
            }
            try check(corners.map(\.x), -82.52, 81.77)
            try check(corners.map(\.y), -56.04, 52.79)
            try check(corners.map(\.z), -4, 29)
            let needle = try XCTUnwrap(corners.filter { $0.x < 40 }.max { $0.z < $1.z })
            XCTAssertEqual(needle.z, 26.5, accuracy: 0.02, "the office tower's needle")
            // The line's two ends.
            let white = zip(model.vertices, corners).filter { $0.0.color == Map3DPalette.ground && $0.1.z < 1.2 && abs(Self.across($0.1)) < 0.45 }.map(\.1)
            let along = white.map(Self.along)
            XCTAssertEqual(try XCTUnwrap(along.min()), 0.3, accuracy: 0.03)
            XCTAssertEqual(try XCTUnwrap(along.max()), 66.2, accuracy: 0.03)
        }
    }

    /// Its windows and glass doors are lit after dark, near and far, and
    /// nothing else.
    func testItsWindowsAreLit() {
        for (full, corners) in [(true, 894), (false, 192)] {
            let panes = Self.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertEqual(panes.count, corners)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.7 })
        }
    }

    /// On the surveyed ground the plaza is where the survey has it: the
    /// white line in sight from end to end, near and far, no wall; hardly a
    /// step or a threshold under the ground and no pane at all; every foot
    /// down in it.
    func testItStandsOnTheSurveyedGround() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        var builder = try Self.scene(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world)), shift = try Self.shift()
        let corners = builder.surveyedCorners(of: Map3DRovaniemiArcticVillage.ground, frame: frame)
        XCTAssertEqual(corners.count, Map3DRovaniemiArcticVillage.ground.corners.count, "every corner listed is one of the grid's")
        for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001) }
        XCTAssertLessThan(builder.steadyGround(x: 0, z: 0), Self.landmark.baseHeight, "it stands at its surveyed height")
        let foot = Self.landmark.baseHeight - Self.landmark.sink
        XCTAssertEqual(foot + Self.floor, 163.261, accuracy: 0.01)
        /// How far `v` stands over the ground.
        func over(_ x: Float, _ y: Float, _ z: Float) -> Float { foot + z - builder.steadyGround(x: x, z: -y) }
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            var line: [Float] = [], level: [Float] = []
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                guard t[0].nz > 0.7 else { continue }
                let onLine = t[0].color == Map3DPalette.ground && t.allSatisfy {
                    abs(Self.across(SIMD3($0.x + shift.east, $0.y + shift.north, 0))) < 0.45 && $0.z < Self.floor + 1.2
                }
                for i in 0...6 {
                    for j in 0...(6 - i) {
                        let u = Float(i) / 6, v = Float(j) / 6, w = 1 - u - v
                        let height = over(t[0].x * w + t[1].x * u + t[2].x * v, t[0].y * w + t[1].y * u + t[2].y * v, t[0].z * w + t[1].z * u + t[2].z * v)
                        if onLine { line.append(height) } else if height > -1, height < 2 { level.append(height) }
                    }
                }
            }
            let feet = model.vertices.filter { $0.z < 0.1 }.map { -over($0.x, $0.y, $0.z) }
            let panes = model.vertices.filter { $0.color == Map3DPalette.paneSky }.map { over($0.x, $0.y, $0.z) }
            let under = Double(level.filter { $0 < 0 }.count) / Double(level.count)
            print("DECISION-2147 \(full ? "near" : "far"): the line \(line.min() ?? 0) to \(line.max() ?? 0) m over the ground (\(line.count) spots); "
                + "\(under * 100)% of \(level.count) low level spots under it, \(level.min() ?? 0) m at most; the panes from \(panes.min() ?? 0) m; "
                + "\(feet.count) feet \(feet.min() ?? 0) to \(feet.max() ?? 0) m in it")
            XCTAssertGreaterThan(line.count, 80)
            XCTAssertGreaterThan(try XCTUnwrap(line.min()), -0.05, "the ground over the Arctic Circle's line")
            XCTAssertLessThan(try XCTUnwrap(line.max()), 0.75, "the line a wall")
            XCTAssertGreaterThan(level.count, 1_000)
            XCTAssertLessThan(under, 0.05)
            XCTAssertGreaterThan(try XCTUnwrap(panes.min()), 0.2, "a window in the ground")
            XCTAssertGreaterThan(feet.count, 300)
            XCTAssertGreaterThan(try XCTUnwrap(feet.min()), 1, "a foot in the air")
        }
    }

    /// The streets round the village have surveyed heights of their own
    /// (decision 1176), so ground the corners put a little too high lies over
    /// them: as the scene is drawn hardly a spot of their lanes is under it.
    func testTheStreetsStayOutOfTheSurveyedGround() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), tiles = try BaseMapTiles(data: XCTUnwrap(ground.baseMap))
        let place = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let scene = Map3DScene(world: world, focus: place, baseMap: tiles, heights: ground.heights, water: ground.water)
        let unit = Double(WorldCoordinate.unitsPerMetre), reach = 240.0
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: WorldRegion(minX: place.x - reach * unit, minY: place.y - reach * unit,
                                                                               maxX: place.x + reach * unit, maxY: place.y + reach * unit),
                               originX: scene.originX, originY: scene.originY)
        let middle = (x: (place.x - scene.originX) / unit, z: (place.y - scene.originY) / unit)
        // Every 2 m of the lanes and lanes' edges, by 4 m squares.
        var spots: [(x: Float, z: Float)] = [], squares: [SIMD2<Int32>: [Int]] = [:]
        func square(_ x: Float, _ z: Float) -> SIMD2<Int32> { SIMD2(Int32((x / 4).rounded(.down)), Int32((z / 4).rounded(.down))) }
        for road in map.groundRoads where road.kind == .minor || road.kind == .service {
            let half = Double(road.kind.width(ramp: road.isRamp)) * 0.45
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let length = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
                guard length > 0.01 else { continue }
                let along = (x: (b.x - a.x) / length, z: (b.z - a.z) / length)
                for at in stride(from: 0, to: length, by: 2) {
                    for side in [-half, 0, half] {
                        let x = a.x + along.x * at - along.z * side, z = a.z + along.z * at + along.x * side
                        guard max(abs(x - middle.x), abs(z - middle.z)) < reach else { continue }
                        squares[square(Float(x), Float(z)), default: []].append(spots.count)
                        spots.append((Float(x), Float(z)))
                    }
                }
            }
        }
        var lanes = [Float](repeating: -.infinity, count: spots.count), land = lanes
        let paved = [Map3DPalette.road(.minor), Map3DPalette.road(.service)]
        for chunk in scene.chunks where Double(chunk.minimum.x) < middle.x + reach && Double(chunk.maximum.x) > middle.x - reach
            && Double(chunk.minimum.z) < middle.z + reach && Double(chunk.maximum.z) > middle.z - reach {
            let mesh = chunk.mesh
            for first in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                let (a, b, c) = (mesh.vertices[Int(mesh.indices[first])], mesh.vertices[Int(mesh.indices[first + 1])], mesh.vertices[Int(mesh.indices[first + 2])])
                let isRoad = paved.contains(a.color)
                let across = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
                guard isRoad || a.color == Map3DPalette.ground, abs(across) > 1e-4 else { continue }
                let low = square(min(a.x, b.x, c.x), min(a.z, b.z, c.z)), high = square(max(a.x, b.x, c.x), max(a.z, b.z, c.z))
                for column in low.x...high.x {
                    for row in low.y...high.y {
                        for n in squares[SIMD2(column, row)] ?? [] {
                            let u = ((b.z - c.z) * (spots[n].x - c.x) + (c.x - b.x) * (spots[n].z - c.z)) / across
                            let v = ((c.z - a.z) * (spots[n].x - c.x) + (a.x - c.x) * (spots[n].z - c.z)) / across
                            guard u >= 0, v >= 0, u + v <= 1 else { continue }
                            let height = u * a.y + v * b.y + (1 - u - v) * c.y
                            if isRoad { lanes[n] = max(lanes[n], height) } else { land[n] = max(land[n], height) }
                        }
                    }
                }
            }
        }
        let drawn = lanes.indices.filter { lanes[$0].isFinite }
        let under = drawn.filter { land[$0] > lanes[$0] }
        print("DECISION-2147: \(under.count) of \(drawn.count) spots of the streets under the ground")
        XCTAssertGreaterThan(drawn.count, 1_500)
        XCTAssertLessThan(Double(under.count) / Double(drawn.count), 0.003, "a street under the ground")
    }

    /// The outlines of its own fifteen buildings, joined into six on the
    /// map, are not drawn again; the shed 2 m off its east end and the rest
    /// of the village are, none of them in it; no street runs through it.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        let footprints = try FootprintTiles(data: Data(contentsOf: XCTUnwrap(pack.buildingsFile), options: .alwaysMapped))
        var builder = try Self.scene(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Self.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }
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
        XCTAssertGreaterThan(street, 0, "on a street")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [SIMD2<Float>] = [], neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays.append(SIMD2(middle.x, -middle.z))
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
            XCTAssertFalse(points.contains { Self.inside($0.x, -$0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2147 the nearest street's edge \(street) m away; not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays.count) drawn within 250 m, the nearest \(neighbour) m away")
        // The post office, the tent, the cabin, the elves' tower's roofed
        // way, the gift house and Santa's office.
        for own in [SIMD2<Float>(-61.6, -13.2), SIMD2(-65.6, 18.8), SIMD2(-60.9, 16), SIMD2(-48.5, 20.6), SIMD2(27.1, 34.5), SIMD2(38.3, -27)] {
            XCTAssertTrue(gone.contains { abs($0.x - own.x) < 2 && abs($0.y - own.y) < 2 }, "drawn again at \(own)")
        }
        XCTAssertEqual(gone.count, 6, "its own outlines and no other")
        let shed = try XCTUnwrap(Self.landmark.keeps.first)
        XCTAssertTrue(stays.contains { abs($0.x - shed.east) < 2 && abs($0.y - shed.north) < 2 }, "the shed by its east end")
        XCTAssertGreaterThan(stays.count, 20)
        XCTAssertGreaterThan(neighbour, 1)
    }

    /// December's big tree stands on the plaza and the reindeer in the open
    /// ground south-west of it, the sled's loop with them, all clear of the
    /// buildings, the posts and the white line, and of one another.
    func testTheTreeAndTheReindeerHaveRoom() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        var builder = try Self.scene(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.addWinterDecor(frame: frame)
        builder.addReindeerHerd(frame: frame)
        let model = Self.landmark.model(full: true)
        // What of it stands over the ground.
        let standing = stride(from: 0, to: model.indices.count - 2, by: 3).map { at in (0..<3).map { model.vertices[Int(model.indices[at + $0])] } }
            .filter { t in t.contains { Self.landmark.baseHeight - Self.landmark.sink + $0.z > builder.steadyGround(x: $0.x, z: -$0.y) } }
            .map { $0.map { Map3DPoint($0.x, 0, -$0.y) } }
        func room(_ at: Map3DPoint) -> Float {
            let flat = Map3DPoint(at.x, 0, at.z)
            return standing.map { t in
                Self.inside(flat.x, flat.z, t) ? 0 : (0..<3).map { Map3DScene.Builder.distance(flat, t[$0], t[($0 + 1) % 3]) }.min() ?? 0
            }.min() ?? 0
        }
        let tree = try XCTUnwrap(builder.state.winter.winterDecor.first { $0.decor == .treeLarge })
        XCTAssertGreaterThan(room(tree.point), Map3DWinterLights.plazaTreeFoot * tree.scale, "the tree's planter")
        XCTAssertTrue(abs(tree.point.x) < 30 && abs(tree.point.z) < 25, "on the plaza")
        let herd = builder.state.reindeer.reindeerHerd
        XCTAssertEqual(herd.map(\.unit), Map3DReindeerHerd.members.map(\.unit))
        var least = Float.infinity
        for member in herd {
            for point in [member.point] + (member.loop?.points ?? []) {
                least = min(least, room(point))
                XCTAssertGreaterThan(Map3DPoint(point.x - tree.point.x, 0, point.z - tree.point.z).length, 8)
            }
        }
        XCTAssertGreaterThan(least, Map3DReindeerHerd.sledRoom.across, "a reindeer in the village")
        XCTAssertNotNil(herd.first { $0.unit == .sledRide }?.loop, "room for the sled")
        print("DECISION-2147 the tree at \(tree.point.x) \(-tree.point.z), \(room(tree.point)) m clear; the herd at \(herd[0].point.x) \(-herd[0].point.z), \(least) m clear")
    }

    // MARK: -

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it. The map's games all begin at one place.
    private static func scene(_ ground: OverseasGround) throws -> Map3DScene.Builder {
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "rovaniemi", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
        builder.state.water.grid = ground.water
        let snapshot = GameWorld.newOverseasGame(ground).railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return builder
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

    private static func along(_ p: SIMD3<Float>) -> Float { (p.x - line.start.x) * line.way.x + (p.y - line.start.y) * line.way.y }
    /// How far `p` is from the Circle's line; far beyond its two stretches.
    private static func across(_ p: SIMD3<Float>) -> Float {
        let at = along(p)
        guard at > line.west.lowerBound - 0.05, at < line.east.upperBound + 0.05 else { return .infinity }
        return (p.y - line.start.y) * line.way.x - (p.x - line.start.x) * line.way.y
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ x: Float, _ z: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.z > z) != (b.z > z) {
            if x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
