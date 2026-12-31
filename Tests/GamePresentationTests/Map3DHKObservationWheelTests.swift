import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2274: the Hong Kong Observation Wheel and its site on the Central
/// waterfront, the studio's second model: its axle where it was surveyed;
/// its paving on the drawn ground and its bases in it all round, whatever
/// lines are bought; clear of the streets and the houses, no tree or lamp of
/// the map's in it; its frame floodlit, its rims' edges and windows lit.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DHKObservationWheelTests: XCTestCase {
    private static let landmark = Map3DHKObservationWheel.registration
    /// The studio's zero, the site's paving, over the model's foot.
    private static let zero: Float = 2.50
    /// The wheel's axle from the middle of the box round the site (east,
    /// north), its height over the paving, and the way along the wheel,
    /// bearing 160.98°, and across it, towards the sea.
    private static let axle = SIMD2<Float>(-8.42, 0)
    private static let hub: Float = 33.40
    private static let along = SIMD2<Float>(sin(160.98 * .pi / 180), cos(160.98 * .pi / 180))
    private static let across = SIMD2<Float>(-along.y, along.x)

    /// Every triangle kept, near and far in the same box; the axle over the
    /// surveyed one, the two rims round it, one circle each side of the
    /// cabins; and the body its ground alone, the rims past both its ends
    /// well over a train.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.hongKong.packFolder)
        let world = GameWorld.newOverseasGame(try HongKongMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let surveyed = frame.worldPosition(latitude: 22.2852905, longitude: 114.1616884)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertEqual((surveyed.x - middle.x) / metre, Double(Self.axle.x), accuracy: 0.1)
        XCTAssertEqual((middle.y - surveyed.y) / metre, Double(Self.axle.y), accuracy: 0.1)
        let body = try XCTUnwrap(Self.landmark.body).map { SIMD2($0.x, $0.y) }
        for (full, triangles) in [(true, 6_944), (false, 2_964)] {
            let model = Self.landmark.model(full: full), vertices = model.vertices
            XCTAssertEqual(model.indices.count / 3, triangles)
            for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), Float(-19.64)), (XCTUnwrap(vertices.map(\.x).max()), 19.65),
                                        (XCTUnwrap(vertices.map(\.y).min()), -29.06), (XCTUnwrap(vertices.map(\.y).max()), 29.06),
                                        (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), 65.65)] {
                XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)")
            }
            // The rims' dark edges, a circle round the axle.
            let edge = vertices.filter { $0.color == Map3DPalette.slateRoofTile }
            XCTAssertGreaterThan(edge.count, 300)
            for point in edge {
                let at = SIMD2(point.x, point.y) - Self.axle, radius = hypot(at.dot(Self.along), point.z - Self.zero - Self.hub)
                XCTAssertEqual(radius, 29.75, accuracy: 0.3, "\(full)")
                XCTAssertGreaterThan(abs(at.dot(Self.across)), 1, "\(full): between the rims, where the cabins hang")
            }
            XCTAssertTrue(edge.contains { (SIMD2($0.x, $0.y) - Self.axle).dot(Self.across) > 1 })
            XCTAssertTrue(edge.contains { (SIMD2($0.x, $0.y) - Self.axle).dot(Self.across) < -1 })
            // Past its body: within the 4 m a landmark keeps from a track
            // low down, the wheel's two ends over 10 m up.
            func past(_ point: Map3DVertex) -> Float {
                zip(body, body.dropFirst() + body.prefix(1)).map { a, b in
                    let way = b - a
                    return -(way.x * (point.y - a.y) - way.y * (point.x - a.x)) / way.dot(way).squareRoot()
                }.max() ?? 0
            }
            let low = try XCTUnwrap(vertices.filter { $0.z - Self.zero < 10 }.map(past).max()), high = try XCTUnwrap(vertices.map(past).max())
            print("DECISION-2274 \(full ? "near" : "far"): \(low) m past its body under 10 m, \(high) m over that")
            XCTAssertLessThan(low, 2.5)
            XCTAssertGreaterThan(high, 10)
        }
    }

    /// After dark its white frame is floodlit, the rims' dark edges shine
    /// and the cabins, booth and pavilions have their windows lit, near and
    /// far; the cabins' red and the ground stay plain, and so does the
    /// colour that has the place of the old model's band of lamps.
    func testItsLights() {
        for full in [true, false] {
            let vertices = Self.landmark.model(full: full).vertices
            func colours(_ layer: Float) -> Set<UInt32> { Set(vertices.filter { $0.layer == layer }.map(\.color)) }
            XCTAssertEqual(colours(Map3DVertex.floodlit), [Map3DPalette.tileWhite], "\(full)")
            XCTAssertEqual(colours(Map3DVertex.glowing), [Map3DPalette.slateRoofTile], "\(full)")
            XCTAssertEqual(colours(LandmarkMesh.curtain), [Map3DPalette.paneSky], "\(full)")
            XCTAssertTrue(colours(LandmarkMesh.plain).isSuperset(of: [Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.platform, Map3DPalette.arcade]))
            XCTAssertFalse(vertices.contains { $0.color == Map3DPalette.tunnelLamp }, "\(full): the old lamps")
            // The cabins' windows all round the wheel.
            let windows = vertices.filter { $0.layer == LandmarkMesh.curtain }
            XCTAssertLessThan(windows.map(\.z).min() ?? .infinity, 10, "\(full)")
            XCTAssertGreaterThan(windows.map(\.z).max() ?? 0, 60, "\(full)")
        }
    }

    /// Its paving on the drawn ground, the ground nowhere half a metre over
    /// or under it, and its bases deep in it all round, near and far.
    func testItStandsOnTheGround() throws {
        let (builder, _) = try Self.scene()
        try Self.checkGround(builder, "nothing bought")
    }

    /// The same with the lines of Central bought: the ground there does not
    /// move, and it stands.
    func testItStandsWithTheLinesBought() async throws {
        let session = try HongKongMapTests.hongKong(demo: true)
        let lines: Set<String> = ["hkmtr|AEL", "hkmtr|TCL", "hkmtr|EAL"]
        let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) { lines.contains($0.lineKey) }
        XCTAssertEqual(outcome?.lines, lines.count, session.message?.text ?? "")
        var (builder, frame) = try Self.scene(session.world)
        try Self.checkGround(builder, "the lines bought")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame, snapshot: session.world.railwaySnapshot()).contains(Self.landmark.id))
    }

    private static func checkGround(_ builder: Map3DScene.Builder, _ name: String) throws {
        let middle = builder.steadyGround(x: 0, z: 0), foot = middle - landmark.sink
        XCTAssertEqual(foot + zero, middle, accuracy: 0.001)
        for full in [true, false] {
            // Where it meets the ground: its bases, and the paving over them.
            let ground = landmark.model(full: full).vertices.filter { $0.z <= zero + 0.01 }.map { builder.steadyGround(x: $0.x, z: -$0.y) - middle }
            let low = try XCTUnwrap(ground.min()), high = try XCTUnwrap(ground.max())
            print("DECISION-2274 \(name) \(full ? "near" : "far"): the ground \(middle) m at its middle, \(low) to \(high) m from that under it")
            XCTAssertGreaterThan(low, -0.5, "\(name): its bases show")
            XCTAssertLessThan(high, 0.5, "\(name): the ground over its paving")
        }
    }

    /// No street for cars runs through it, the rims over them included, and
    /// none of the real buildings round it stands in it; those not drawn
    /// again are its own.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground()
        var (builder, frame) = try Self.scene()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2274 the nearest street's edge \(street) m away")
        XCTAssertGreaterThan(street, 3, "on a street")
        XCTAssertLessThan(street, 30, "the streets round it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [(middle: SIMD2<Float>, clear: Float)] = []
        for building in Map3DFootprints(tiles: try HongKongBuildingsTests.tiles(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard ring.contains(where: { hypot($0.x, $0.z) < 150 }) else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            var clear = Float.infinity
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                clear = min(clear, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
            stays.append((SIMD2(middle.x, -middle.z), clear))
        }
        print("DECISION-2274 not drawn \(gone); drawn within 150 m \(stays)")
        XCTAssertTrue(gone.allSatisfy { hypot($0.x, $0.y) < 30 }, "a neighbour taken with it")
        XCTAssertFalse(stays.isEmpty, "nothing round it")
        XCTAssertGreaterThan(stays.map(\.clear).min() ?? 0, 3, "a house in it")
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// on its site; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInIt() throws {
        let ground = try HongKongMapTests.ground(), (builder, _) = try Self.scene()
        let half = 110 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                               baseMap: try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst())),
                               cityTiles: [], heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil,
                               water: ground.water)
        let props = scene.chunks.flatMap(\.props).map { SIMD2($0.transform[12], -$0.transform[14]) }
        let body = try XCTUnwrap(Self.landmark.body).map { SIMD2($0.x, $0.y) }
        let standing = props.filter { at in
            zip(body, body.dropFirst() + body.prefix(1)).allSatisfy { a, b in (b.x - a.x) * (at.y - a.y) - (b.y - a.y) * (at.x - a.x) > 0 }
        }
        print("DECISION-2274 props \(props.count), in it \(standing)")
        XCTAssertTrue(standing.isEmpty)
        XCTAssertFalse(props.isEmpty, "nothing round it")
    }

    /// A line through its deck leaves it out; a tunnel under it does not,
    /// nor a line 8 m past its foot, inside the box round it.
    func testTheTrackKeepsClear() throws {
        func stands(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) throws -> Bool {
            var (crossed, frame) = try Self.scene()
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(Self.landmark.id)
        }
        XCTAssertFalse(try stands(Self.along * -60, Self.along * 60), "through its deck")
        XCTAssertTrue(try stands(Self.along * -60, Self.along * 60, .tunnel), "a tunnel under it")
        let past = Self.along * 28
        XCTAssertTrue(try stands(past - Self.across * 60, past + Self.across * 60), "past its foot")
    }

    // MARK: -

    /// The scene round it, its middle at the scene's, on the ground as the
    /// map draws it in `played` or a new game.
    private static func scene(_ played: GameWorld? = nil) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try HongKongMapTests.ground()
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
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return (builder, frame)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}

private extension SIMD2<Float> {
    func dot(_ other: SIMD2<Float>) -> Float { (self * other).sum() }
}
