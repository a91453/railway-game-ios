import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2045: Suzakumon, the main gate of the Heijo Palace site in Nara,
/// and the three stretches of earthen wall either side of it, the studio's
/// model: over the very ground it was surveyed on, its foot down in the ground
/// and nothing of the ground over its paving wherever the game began, no
/// street through it, its walls' own outlines alone taken from the map and
/// the hut south of the eastern wall left there.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHeijoSuzakumonTests: XCTestCase {
    private static let landmark = Map3DHeijoSuzakumon.registration
    /// The studio's datum, the ground at the middle of the gate, over the
    /// model's foot.
    private static let datum: Float = 3

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it from its origin, where it is registered.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        XCTAssertEqual(Self.landmark.latitude, 34.686925)
        XCTAssertEqual(Self.landmark.longitude, 135.794284)
        for (full, triangles) in [(true, 3_196), (false, 1_298)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            func expect(_ points: [Map3DVertex], _ expected: [Float], _ name: String) throws {
                let xs = points.map(\.x), ys = points.map(\.y), zs = points.map { $0.z - Self.datum }
                let found = try [xs.min(), xs.max(), ys.min(), ys.max(), zs.min(), zs.max()].map { try XCTUnwrap($0) }
                for (found, wanted) in zip(found, expected) { XCTAssertEqual(found, wanted, accuracy: 0.02, "\(name) \(full)") }
            }
            try expect(model.vertices, [-85.68, 86.03, -13.80, 13.80, -3.00, 23.31], "its box")
            try expect(model.vertices.filter { $0.color == Map3DPalette.plaza && $0.z > Self.datum }, [-25.50, 25.50, -13.80, 13.80, 0.15, 0.15], "the paving")
            // The walls are earthen yellow, the gate's own plaster white.
            let earth = model.vertices.filter { $0.color == Map3DPalette.slatGold && abs($0.x) > 26 }
            XCTAssertGreaterThan(try XCTUnwrap(earth.map(\.x).max()), 85)
            XCTAssertLessThan(try XCTUnwrap(earth.map(\.x).min()), -84.5)
            XCTAssertTrue(model.vertices.allSatisfy { $0.color != Map3DPalette.paved || abs($0.x) < 20 }, "no white wall")
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "it has no glass")
        }
    }

    /// From each of Kansai's beginnings, the foot of the gate and of every
    /// wall, near and far, is down in the ground, a metre and a half out from
    /// it too, and neither the ground nor the land the map draws on it is
    /// over the paving.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let models = [true, false].map { Self.landmark.model(full: $0) }
        let feet = Set(models.flatMap { $0.vertices.filter { $0.z < 0.011 } }.map { SIMD2($0.x, $0.y) })
        XCTAssertGreaterThan(feet.count, 40)
        XCTAssertLessThan(try XCTUnwrap(feet.map(\.x).min()), -84)
        XCTAssertGreaterThan(try XCTUnwrap(feet.map(\.x).max()), 85)
        // Its paving is level: each place on it once.
        let paving = Set(models.flatMap { Self.spots(of: $0) { $0.color == Map3DPalette.plaza && $0.z > Self.datum } }.map { SIMD3($0.x, $0.y, $0.z) })
        XCTAssertGreaterThan(paving.count, 1_000)
        var least = Float.infinity, clear = Float.infinity, covers = Set<Map3DBaseMap.Cover>(), seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            func over(_ x: Float, _ y: Float) -> Float { builder.steadyGround(x: x, z: -y) - foot }
            let round = stride(from: Float(-96), through: 96, by: 8).flatMap { x in [Float(-16), 0, 16].map { over(x, $0) } }
            guard seen.insert(round).inserted else { continue }
            for p in feet {
                least = min(least, over(p.x, p.y))
                for step in 0..<8 {
                    let turn = Float(step) * Float.pi / 4
                    least = min(least, over(p.x + 1.5 * cos(turn), p.y + 1.5 * sin(turn)))
                }
            }
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let areas = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).areas
                .filter { $0.bounds.minX < 26 && $0.bounds.maxX > -26 && $0.bounds.minZ < 14 && $0.bounds.maxZ > -14 }
                .map { (cover: $0.cover, ring: ($0.rings.first ?? []).map { Map3DPoint(Float($0.x), 0, Float($0.z)) }) }
            for spot in paving {
                let here = areas.filter { Self.inside(spot.x, spot.y, $0.ring) }.map(\.cover)
                covers.formUnion(here)
                clear = min(clear, spot.z - over(spot.x, spot.y) - (here.map { Map3DScene.Builder.lift(of: $0) }.max() ?? 0))
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
        print("DECISION-2045 its feet at least \(least) m in the ground, its paving at least \(clear) m over it; the map's land there \(covers)")
        XCTAssertGreaterThan(least, 2, "in the air")
        XCTAssertGreaterThan(clear, 0.02, "the ground over its paving")
    }

    /// No street runs near it; its three walls' own outlines (ways 592409737,
    /// 592409738 and 592409739) are not drawn again (the map pack has none of
    /// the gate, way 378251094), and every other building round it is, the hut
    /// (way 592409736) 2 m south of the eastern wall too.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0, street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2) + Map3DScene.Builder.sidewalk(of: road.kind)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                streets += 1
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2045 the nearest street's edge \(street) m away of \(streets)")
        XCTAssertGreaterThan(streets, 5, "Nara's own base map")
        XCTAssertGreaterThan(street, 30, "a street by it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays: [SIMD2<Float>] = []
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
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2045 not drawn \(gone.map { "\($0.x) \($0.y)" }); drawn \(stays.map { "\($0.x) \($0.y)" })")
        func holds(_ list: [SIMD2<Float>], _ x: Float, _ y: Float) -> Bool { list.contains { hypot($0.x - x, $0.y - y) < 3 } }
        XCTAssertEqual(gone.count, 3, "its own outlines alone")
        for (name, x, y) in [("wall by the gate, west", Float(-22), Float(0.4)), ("eastern wall", 51.5, 0.1), ("western wall", -60.7, 0.2)] {
            XCTAssertTrue(holds(gone, x, y), name)
        }
        XCTAssertTrue(holds(stays, 38.9, -5.9), "the hut south of the eastern wall")
    }

    /// The real Kintetsu Nara Line runs 100 m north of it: bought, its track
    /// is laid clear of the gate and its walls, which stay standing.
    @MainActor
    func testItStandsBesideTheNaraLine() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["kintetsu:A"], on: session)
        let landmark = Self.landmark, world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let place = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }.map { a, b in
            points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }.min() ?? .infinity
        print("DECISION-2045 the Nara Line bought: the nearest track \(track) m away")
        XCTAssertTrue(built.contains(landmark.id))
        XCTAssertGreaterThan(track, 50, "the line laid by the gate")
        XCTAssertLessThan(track, 200, "the line that passes it")
    }

    // MARK: -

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

    /// The level triangles of `model` that hold only corners `where`, a
    /// point every metre or so of them.
    private static func spots(of model: LandmarkMesh, where holds: (Map3DVertex) -> Bool) -> [Map3DVertex] {
        var spots: [Map3DVertex] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
            guard a.nz > 0.9, holds(a), holds(b), holds(c) else { continue }
            let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) {
                    let u = Float(i) / Float(steps), v = Float(j) / Float(steps)
                    var spot = a
                    spot.x += (b.x - a.x) * u + (c.x - a.x) * v
                    spot.y += (b.y - a.y) * u + (c.y - a.y) * v
                    spot.z += (b.z - a.z) * u + (c.z - a.z) * v
                    spots.append(spot)
                }
            }
        }
        return spots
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
