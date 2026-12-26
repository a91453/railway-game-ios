import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2270: Che Kung Temple at Sha Tin, the studio's model of the whole
/// precinct: as it was passed, facing where it was surveyed to; its courts at
/// their measured heights with the ground round them the same before and after
/// the Tuen Ma Line beside it is bought, the hill cut away over them and
/// nothing left bare; its own outlines alone taken from the map; and clear of
/// the line's viaduct.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DCheKungTempleTests: XCTestCase {
    private static let landmark = Map3DCheKungTemple.registration
    /// The studio's zero over the model's foot and over the datum.
    private static let zero: Float = 3.50, level: Float = 3.70

    /// Every triangle kept, near and far in the same box; the pearl over the
    /// middle of the main hall the highest, behind the gate; no glass.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark, half = landmark.size
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.hongKong.packFolder)
        for (full, triangles) in [(true, 9_496), (false, 3_998)] {
            let model = landmark.model(full: full), vertices = model.vertices
            XCTAssertEqual(model.indices.count / 3, triangles)
            for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), -half.x / 2), (XCTUnwrap(vertices.map(\.x).max()), half.x / 2),
                                        (XCTUnwrap(vertices.map(\.y).min()), -half.y / 2), (XCTUnwrap(vertices.map(\.y).max()), half.y / 2),
                                        (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), half.z)] {
                XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)")
            }
            XCTAssertFalse(vertices.contains(where: \.isWindow), "it has no glass")
            // Decision 2242: its walls, generals and gold are lit at night,
            // the green of its roofs is not.
            let lit = Set(vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
            XCTAssertEqual(lit, [Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.portal, Map3DPalette.slatGold], "lit at night")
            XCTAssertTrue(vertices.allSatisfy { $0.layer == LandmarkMesh.plain || $0.layer == Map3DVertex.floodlit }, "nothing of it glows")
            print("DECISION-2270", full ? "near" : "far", "floodlit share", Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit))
            // On the line back from the gate, which faces 233 degrees.
            let pearl = try XCTUnwrap(vertices.max { $0.z < $1.z })
            XCTAssertGreaterThan(pearl.x * 0.8 + pearl.y * 0.6, 5, "the hall behind the middle")
            XCTAssertLessThan(abs(pearl.x * 0.6 - pearl.y * 0.8), 6, "on its axis")
        }
    }

    /// The ground the map draws round it is the same before and after the
    /// Tuen Ma Line is bought, which without the fixed corners it is not; and
    /// the temple stands at one height.
    func testTheGroundIsTheSameWithTheLineBought() async throws {
        let ground = try HongKongMapTests.ground(), world = try await Self.bought().world
        let before = try Self.scene(ground), after = try Self.scene(ground, world: world)
        let levelled = try Self.scene(ground, fixed: false), levelledAfter = try Self.scene(ground, world: world, fixed: false)
        XCTAssertEqual(before.builder.surveyedCorners(of: Map3DCheKungTemple.ground, frame: before.frame).count, 12, "every corner listed is one of the grid's")
        var most: Float = 0, loose: Float = 0, spots = 0
        for x in stride(from: Float(-60), through: 60, by: 4) {
            for y in stride(from: Float(-60), through: 60, by: 4) {
                spots += 1
                most = max(most, abs(before.builder.steadyGround(x: x, z: -y) - after.builder.steadyGround(x: x, z: -y)))
                loose = max(loose, abs(levelled.builder.steadyGround(x: x, z: -y) - levelledAfter.builder.steadyGround(x: x, z: -y)))
            }
        }
        for corner in Map3DCheKungTemple.ground.corners {
            for (name, scene) in [("before", before), ("after", after)] {
                XCTAssertEqual(scene.builder.steadyGround(x: corner.east, z: -corner.north), corner.height, accuracy: 0.1, "\(name) \(corner)")
            }
        }
        let middles = [before, after, levelled, levelledAfter].map { $0.builder.steadyGround(x: 0, z: 0) }
        print("DECISION-2270 the ground at its middle \(middles[0]) m, the line bought \(middles[1]) m; without the fixed corners \(middles[2]) and \(middles[3]) m; over \(spots) spots it moves \(most) m at most, without them \(loose) m")
        XCTAssertLessThan(most, 0.01)
        XCTAssertGreaterThan(loose, 1, "the fixed corners are no longer needed")
        for (name, scene) in [("before", before), ("after", after)] {
            var builder = scene.builder
            XCTAssertTrue(builder.addHongKongLandmarks(frame: scene.frame, snapshot: scene.builder.world.railwaySnapshot()).contains(Self.landmark.id), name)
            let foot = try XCTUnwrap(builder.state.landmarks.placedGround[Self.landmark.id])
            XCTAssertEqual(foot + Self.zero, Self.level, accuracy: 0.001, "\(name): the studio's zero")
        }
    }

    /// Nothing the map lays as ground over any court or paving, near or far,
    /// before and after the line is bought; no hole beside it; its foot in
    /// the ground everywhere.
    func testNothingLiesOverItsCourts() async throws {
        let ground = try HongKongMapTests.ground(), landmark = Self.landmark
        for (name, world) in [("before", nil), ("after", try await Self.bought().world)] as [(String, GameWorld?)] {
            let (planned, _) = try Self.scene(ground, world: world)
            XCTAssertEqual(planned.state.terraces.stands[landmark.id], true, name)
            let foot = landmark.baseHeight - landmark.sink, laid = Self.laid(planned)
            let walls = try XCTUnwrap(planned.state.terraces.walls[landmark.id]), paving = Self.tops(walls)
            for full in [true, false] {
                let body = Self.tops(landmark.model(full: full), foot: foot)
                var spots = 0, uncut = -Float.infinity, buried = -Float.infinity, over = -Float.infinity, deep = Float.infinity, bare = 0, holes = 0
                var outside: [SIMD2<Float>] = [], paved = 0
                for x in stride(from: Float(-56.13), to: 56, by: 0.5) {
                    for y in stride(from: Float(-56.17), to: 56, by: 0.5) {
                        let heights = body.heights(x, -y), own = planned.steadyGround(x: x, z: -y), top = laid.heights(x, -y).max()
                        let terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                        if let highest = heights.max() {
                            spots += 1
                            deep = min(deep, own - foot)
                            guard let terrace else {
                                over = max(over, own - highest)
                                outside.append(SIMD2(x, y))
                                continue
                            }
                            let floor = foot + terrace.floor(x: x, y: y)
                            uncut = max(uncut, own - floor)
                            if let top { buried = max(buried, top - floor) }
                            // A court's paving is the model's own.
                            if terrace.surface == nil, highest < floor { bare += 1 }
                        } else if let terrace, terrace.surface == .stone {
                            // The map's own paving there, at its own height.
                            paved += 1
                            let floor = foot + terrace.floor(x: x, y: y)
                            if let top { buried = max(buried, top - floor) }
                            if !paving.heights(x, -y).contains(where: { abs($0 - floor) < 0.02 }) { bare += 1 }
                        } else if top == nil {
                            holes += 1
                        }
                    }
                }
                print("DECISION-2270 \(name) \(full ? "near" : "far"): \(spots) spots; the ground \(uncut) m over its courts before the cut, \(buried) m after; \(outside.count) spots of it past the terraces, the ground \(over) m over them; its foot \(deep) m in the ground at least; \(paved) spots of paving beside it; \(bare) bare, \(holes) holes")
                XCTAssertGreaterThan(spots, 15_000)
                XCTAssertGreaterThan(uncut, 5, "the hill it was cut out of")
                XCTAssertLessThan(buried, 0.001, "the ground over its paving")
                XCTAssertGreaterThan(deep, 2, "in the air")
                XCTAssertEqual(bare, 0, "a court that is not the model's")
                XCTAssertEqual(holes, 0, "a hole beside it")
            }
            print("DECISION-2270 \(name): \(walls.triangleCount) triangles of walls and paving")
            XCTAssertLessThan(walls.triangleCount, 1_500)
            // The slope down to the gate starts at the street's ground.
            for corner in Map3DCheKungTemple.terraces[9].ring.prefix(2) {
                let street = planned.steadyGround(x: corner.x, z: -corner.y)
                print("DECISION-2270 \(name): the slope's top at \(corner.x) \(corner.y) \(foot + corner.z) m, the ground there \(street) m")
                XCTAssertEqual(foot + corner.z, street, accuracy: 0.4)
            }
        }
    }

    /// Of the real buildings round it only its own outlines are not drawn
    /// again, and none of the others stands in it or on its paving; no street
    /// for cars reaches either.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground(), landmark = Self.landmark
        var (builder, frame) = try Self.scene(ground)
        let body = Self.tops(landmark.model(full: true), foot: 0.2)
        func inside(_ p: Map3DPoint) -> Bool { !body.heights(p.x, p.z).isEmpty || landmark.terraces.contains { $0.holds(x: p.x, y: -p.z) } }
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets: [String: Int] = [:]
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                guard length > 0.01 else { continue }
                let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                for step in 0...steps {
                    let p = from + (to - from) * (Float(step) / Float(steps))
                    if inside(p) || inside(p + side) || inside(p - side) { streets["\(road.kind)", default: 0] += 1 }
                }
            }
        }
        print("DECISION-2270 streets over it, half metres: \(streets)")
        XCTAssertTrue(streets.isEmpty, "\(streets)")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [(middle: SIMD2<Float>, inside: Int)] = []
        for building in Map3DFootprints(tiles: try HongKongBuildingsTests.tiles(), frame: frame, region: builder.region).buildings {
            guard let corners = building.rings.first, corners.count >= 3 else { continue }
            let ring = corners.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 150 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            let at = SIMD2(middle.x, -middle.z)
            guard Self.triangles(alone) > placed else { gone.append(at); continue }
            stays.append((at, ring.filter(inside).count))
        }
        print("DECISION-2270 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" })")
        print("DECISION-2270 drawn \(stays.count): \(stays.map { "\($0.middle.x) \($0.middle.y): \($0.inside)" })")
        XCTAssertTrue(gone.allSatisfy { hypot($0.x, $0.y) < 45 }, "a neighbour taken with it")
        XCTAssertGreaterThan(gone.count, 0)
        XCTAssertGreaterThan(stays.count, 3)
        XCTAssertTrue(stays.allSatisfy { $0.inside == 0 }, "a house in it")
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// on it; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInIt() throws {
        let ground = try HongKongMapTests.ground(), (builder, _) = try Self.scene(ground)
        let half = 110 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                               baseMap: try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst())),
                               cityTiles: [], heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil,
                               water: ground.water)
        let body = Self.tops(Self.landmark.model(full: true), foot: 0)
        let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], $0.transform[13], $0.transform[14]) }
        let standing = props.filter { !body.heights($0.x, $0.z).isEmpty }
        let paved = props.filter { p in Self.landmark.terraces.contains { $0.holds(x: p.x, y: -p.z) } && body.heights(p.x, p.z).isEmpty }
        print("DECISION-2270 props \(props.count), in it \(standing), on the paving beside it \(paved)")
        XCTAssertTrue(standing.isEmpty)
        XCTAssertFalse(props.isEmpty, "nothing round it")
    }

    /// The Tuen Ma Line's viaduct passes clear of it, and it stands on; a
    /// line across its courts leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() async throws {
        let ground = try HongKongMapTests.ground(), world = try await Self.bought().world, snapshot = world.railwaySnapshot()
        var (builder, frame) = try Self.scene(ground, world: world)
        _ = builder.addTrack(snapshot)
        let points = Self.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }
        var nearest = Float.infinity
        for line in builder.state.track.trackLines {
            for (a, b) in zip(line.points, line.points.dropFirst()) where min(hypot(a.x, a.z), hypot(b.x, b.z)) < 300 {
                nearest = min(nearest, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity)
            }
        }
        print("DECISION-2270 the Tuen Ma Line's track \(nearest) m away")
        XCTAssertGreaterThan(nearest, 20)
        XCTAssertLessThan(nearest, 200, "the line is not beside it")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(Self.landmark.id))

        func stands(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) throws -> Bool {
            var (crossed, frame) = try Self.scene(ground)
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(Self.landmark.id)
        }
        XCTAssertFalse(try stands(SIMD2(-80, 0), SIMD2(80, 0)), "through the courts")
        XCTAssertTrue(try stands(SIMD2(-80, 0), SIMD2(80, 0), .tunnel), "a tunnel under them")
        XCTAssertTrue(try stands(SIMD2(-70, 30), SIMD2(-20, 60)), "past them, across the corner of the square round it")
    }

    // MARK: -

    /// A game with the Tuen Ma Line laid.
    private static func bought() async throws -> GameSession {
        let session = try HongKongMapTests.hongKong(demo: true)
        let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) { $0.lineKey == "hkmtr|TML" }
        XCTAssertEqual(outcome?.lines, 1, session.message?.text ?? "")
        return session
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it (or, not `fixed`, as the scene levels it) and its terraces
    /// planned.
    private static func scene(_ ground: OverseasGround, world played: GameWorld? = nil, fixed: Bool = true) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        var world = played ?? GameWorld.newOverseasGame(ground)
        if played == nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        if fixed {
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.planLandmarkTerraces(snapshot, frame: frame)
        }
        return (builder, frame)
    }

    /// The ground as the map lays it, its terraces cut.
    private static func laid(_ planned: Map3DScene.Builder) -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        return Tops(builder.nearMeshes.values.flatMap(corners).filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 130 } })
    }

    private static func tops(_ mesh: Map3DMesh) -> Tops { Tops(corners(of: mesh)) }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }

    private static func tops(_ model: LandmarkMesh, foot: Float) -> Tops {
        Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }
        })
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
                guard v >= 0, w >= 0, v + w <= 1 else { return nil }
                return a.y + (b.y - a.y) * v + (c.y - a.y) * w
            }
        }
    }
}
