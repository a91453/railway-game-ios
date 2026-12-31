import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2233: the whole precinct of Saidaiji in Nara, the studio's one
/// model of its halls, gates, walls and courts: as it was passed; the 64 m
/// ground under it at the surveyed heights, over none of its courts, paths
/// and steps and up to its walls' feet all round; only its own outlines not
/// drawn again, no street and no neighbour in it. (`Map3DLandmarkRegistryTests` holds
/// its hashes, size and budgets.)
final class Map3DSaidaijiNaraTests: XCTestCase {
    private static let landmark = Map3DSaidaijiNara.registration
    /// The studio's origin, its zero over the sea and over the model's foot.
    private static let origin = (latitude: 34.693500, longitude: 135.779500)
    private static let zero: Float = 72.50, datum: Float = 2.50
    /// From the studio's origin to where it is registered.
    private static let shift = (east: Float(23.65), north: Float(-30.58))
    /// What the courts, paths, lawns and steps are laid in.
    private static let paving: Set<UInt32> = [Map3DPalette.terrazzo, Map3DPalette.platform, Map3DPalette.plaza, Map3DPalette.embankment]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, so the halls stand on their own outlines.
    func testItStandsAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual(Float((to.x - from.x) / metre), Self.shift.east, accuracy: 0.02)
        XCTAssertEqual(Float(-(to.y - from.y) / metre), Self.shift.north, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 9_522), (false, 3_974)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + Self.shift.east, $0.y + Self.shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -99.00, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 146.31, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -108.60, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 47.45, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -2.50, accuracy: 0.011)
            // The main hall's ridge, 16.88 m over its court.
            let ridge = try XCTUnwrap(corners.max { $0.z < $1.z })
            XCTAssertEqual(ridge.z, 19.00, accuracy: 0.011)
            XCTAssertLessThan(hypot(ridge.x + 3.6, ridge.y - 14.9), 8, "the main hall")
            // The Shio hall alone is vermilion under its eaves.
            let red = corners.indices.filter { model.vertices[$0].color == Map3DPalette.terracottaTile }.map { corners[$0] }
            XCTAssertGreaterThan(red.count, 20)
            XCTAssertTrue(red.allSatisfy { abs($0.x - 103) < 12 && abs($0.y - 6) < 12 })
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain || $0.layer == Map3DVertex.floodlit || $0.layer == Map3DVertex.glowing }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings the ground is the surveyed one and
    /// the studio's zero where the registration says; near and far, none of
    /// the ground is over a court, a path or a step, and all round it reaches
    /// over the top of the underground part of the walls.
    func testItStandsOnTheSurveyedGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            var builder = try Self.scene(ground, start: start)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let corners = builder.surveyedCorners(of: Map3DSaidaijiNara.ground, frame: frame)
            XCTAssertEqual(corners.count, Map3DSaidaijiNara.ground.corners.count, "every corner listed is one of the grid's")
            for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001) }
            let foot = Self.foot(builder)
            XCTAssertEqual(foot + Self.datum, Self.zero, accuracy: 0.03)
            var heights: [Float] = []
            for full in [true, false] {
                let model = Self.landmark.model(full: full)
                let paved = Tops(stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at -> [Map3DPoint]? in
                    let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                    guard corners.allSatisfy({ Self.paving.contains($0.color) }) else { return nil }
                    let ring = corners.map { Map3DPoint($0.x, $0.z, -$0.y) }, normal = (ring[1] - ring[0]).cross(ring[2] - ring[0])
                    return normal.y > 0.7 * normal.length ? ring : nil
                })
                var points = 0, least = Float.infinity
                for x in stride(from: Float(-122.3), to: 123, by: 0.9) {
                    for y in stride(from: Float(-77.7), to: 78, by: 0.9) {
                        guard let top = paved.heights(x, -y).max() else { continue }
                        points += 1
                        let laid = builder.steadyGround(x: x, z: -y) - foot
                        heights.append(laid)
                        least = min(least, top - laid)
                    }
                }
                // Its walls' outermost feet, which reach the ground's side of the wall.
                let feet = model.vertices.filter { $0.z < 0.01 }
                let shown = feet.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot - Self.datum }
                print("DECISION-2233 \(full ? "near" : "far"): \(points) points of its courts at least \(least) m over the ground;",
                      "the ground \(shown.min() ?? 0) to \(shown.max() ?? 0) m over the underground part at \(feet.count) feet")
                XCTAssertGreaterThan(points, 20_000)
                XCTAssertGreaterThan(least, 0.15)
                XCTAssertGreaterThan(feet.count, 30)
                XCTAssertGreaterThan(try XCTUnwrap(shown.min()), 0, "the underground part of a wall over the ground")
            }
            seen.insert(heights)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
        // A chunk built apart, holding a corner of it, has the same ground.
        let metre = Double(WorldCoordinate.unitsPerMetre), whole = try Self.scene(ground, start: 0)
        for (east, south) in [(-300.0, -300.0), (300, 300)] {
            let part = try Self.scene(ground, start: 0, east: east * metre, south: south * metre, half: 290)
            for x in stride(from: Float(-120), through: 120, by: 20) {
                for z in stride(from: Float(-80), through: 80, by: 20) {
                    XCTAssertEqual(whole.steadyGround(x: x, z: z), part.steadyGround(x: x, z: z), accuracy: 0.001)
                }
            }
        }
    }

    /// No street runs through it; its own outlines are not drawn again, and
    /// every other building beside it is.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let model = Self.landmark.model(full: true)
        let plan = Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, $0.z, -$0.y) }
        })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), way = to - from
                guard Map3DScene.Builder.distance(.zero, from, to) < 200, way.length > 0.1 else { continue }
                streets += 1
                let side = Map3DPoint(-way.z, 0, way.x) * (half / way.length), steps = max(1, Int(way.length))
                for step in 0...steps {
                    for edge in [side * -1, .zero, side] {
                        let p = from + way * (Float(step) / Float(steps)) + edge
                        XCTAssertTrue(plan.heights(p.x, p.z).isEmpty, "a \(road.kind) through it at \(p.x), \(-p.z)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(streets, 20)

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone = 0, beside: [SIMD2<Float>] = [], stays = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x) < 180, abs(middle.z) < 140 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone += 1
                if plan.heights(middle.x, middle.z).isEmpty { beside.append(SIMD2(middle.x, -middle.z)) }
                continue
            }
            stays += 1
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                let steps = max(1, Int((b - a).length * 2))
                XCTAssertTrue((0...steps).allSatisfy { step in
                    let p = a + (b - a) * (Float(step) / Float(steps))
                    return plan.heights(p.x, p.z).isEmpty
                }, "the building at \(middle.x), \(-middle.z) drawn in it")
            }
        }
        print("DECISION-2233 gone \(gone) stays \(stays), beside it \(beside)")
        // Its own, and two sheds of the temple that reach over its walls.
        XCTAssertEqual(gone, 30)
        XCTAssertEqual(beside.count, 2)
        for shed in [SIMD2<Float>(51.8, -2.4), SIMD2(28.4, -8.6)] { XCTAssertTrue(beside.contains { hypot($0.x - shed.x, $0.y - shed.y) < 1 }) }
        XCTAssertGreaterThan(stays, 150)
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
