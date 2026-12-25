import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2057: the keep of Amagasaki Castle in Hyogo, the studio's model
/// of the keep on its stone wall, the turret and entrance wings, the stone
/// steps, the gravel court and the moat: over the very ground it was surveyed
/// on, its foot down in the ground and nothing of the map's ground over its
/// court, lawn or moat wherever the game began, no street through it and its
/// own outline alone taken from the map.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DAmagasakiCastleTests: XCTestCase {
    private static let landmark = Map3DAmagasakiCastle.registration
    /// The studio's origin, the middle of the keep's outline, from which it
    /// measured everything, and its datum there (the ground before the
    /// southern steps) over the model's foot.
    private static let origin = (latitude: 34.7166746, longitude: 135.4187704)
    private static let datum: Float = 1.8

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, with the nine stone steps and the entrance's
    /// five counted on the photographs. It is registered at the middle of its
    /// footprint, 7.7 m from the studio's origin, and stands where it would
    /// at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(shift.east, 3.71, accuracy: 0.01)
        XCTAssertEqual(shift.north, -6.71, accuracy: 0.01)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_200), (false, 1_342)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }, zs = model.vertices.map { $0.z - Self.datum }
            let found = try [xs.min(), xs.max(), ys.min(), ys.max(), zs.min(), zs.max()].map { try XCTUnwrap($0) }
            for (found, wanted) in zip(found, [Float(-25.39), 32.81, -37.43, 24.01, -1.80, 25.59]) { XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)") }
            // The level treads, the stone flight's and the entrance's.
            let treads = model.vertices.filter { $0.nz > 0.9999 }.map { (x: $0.x + shift.east, y: $0.y + shift.north, z: (($0.z - Self.datum) * 100).rounded() / 100, color: $0.color) }
            let stone = Set(treads.filter { $0.color == Map3DPalette.limestoneWarm && $0.x < -8.7 && $0.z > 0 && $0.z < 3 }.map(\.z))
            XCTAssertEqual(stone.sorted(), [0.28, 0.56, 0.84, 1.12, 1.41, 1.69, 1.97, 2.25, 2.53], "\(full)")
            let entrance = Set(treads.filter { $0.color == Map3DPalette.concrete && $0.x > -3.4 && $0.x < -0.1 && $0.y > -11.65 && $0.y < -7 && $0.z < 1 }.map(\.z))
            XCTAssertEqual(entrance.sorted(), [0.18, 0.36, 0.54, 0.72, 0.88, 0.90], "five and the ramp's landing beside them, 0.88: \(full)")
        }
    }

    /// Its windows are glass, all upright, lit after dark; nothing else is.
    func testOnlyItsWindowsAreGlass() {
        for full in [true, false] {
            let panes = Self.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 })
            XCTAssertEqual(Set(panes.map(\.color)), [Map3DPalette.signBracket], "\(full)")
        }
    }

    /// From each of Kansai's beginnings, its foot, near and far, is down in
    /// the ground, a metre and a half out from it too, and neither the ground
    /// nor what the base map draws on it (the park's grass, the real moat) is
    /// over its court, its lawn or its own moat.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let models = [true, false].map { Self.landmark.model(full: $0) }
        let feet = Set(models.flatMap { $0.vertices.filter { $0.z < 0.011 } }.map { SIMD2($0.x, $0.y) })
        XCTAssertGreaterThan(feet.count, 40)
        XCTAssertLessThan(try XCTUnwrap(feet.map(\.x).min()), -29)
        XCTAssertGreaterThan(try XCTUnwrap(feet.map(\.x).max()), 29)
        // What lies about the castle, level: each place on it once.
        let paving = Set(models.flatMap { Self.spots(of: $0) { Self.floors.contains($0.color) && $0.z > Self.datum && $0.z < Self.datum + 0.35 } }.map { SIMD3($0.x, $0.y, $0.z) })
        XCTAssertGreaterThan(paving.count, 1_000)
        var least = Float.infinity, clear = Float.infinity, covers = Set<Map3DBaseMap.Cover>(), seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            func over(_ x: Float, _ y: Float) -> Float { builder.steadyGround(x: x, z: -y) - foot }
            let round = stride(from: Float(-32), through: 32, by: 8).flatMap { x in stride(from: Float(-32), through: 32, by: 8).map { over(x, $0) } }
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
                .filter { $0.bounds.minX < 30 && $0.bounds.maxX > -30 && $0.bounds.minZ < 31 && $0.bounds.maxZ > -31 }
                .map { (cover: $0.cover, ring: ($0.rings.first ?? []).map { Map3DPoint(Float($0.x), 0, Float($0.z)) }) }
            for spot in paving {
                let here = areas.filter { Self.inside(spot.x, spot.y, $0.ring) }.map(\.cover)
                covers.formUnion(here)
                clear = min(clear, spot.z - over(spot.x, spot.y) - (here.map { Map3DScene.Builder.lift(of: $0) }.max() ?? 0))
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
        print("DECISION-2057 its feet at least \(least) m in the ground, its court, lawn and moat at least \(clear) m over it; the map's land there \(covers)")
        XCTAssertTrue(covers.contains(.park) && covers.contains(.water), "the park and the moat of the base map: \(covers)")
        XCTAssertGreaterThan(least, 1, "in the air")
        XCTAssertGreaterThan(clear, 0.02, "the map's ground over its own")
    }

    /// The streets round it run clear of it; its own outline (way 687765338)
    /// is not drawn again and none of the buildings round it is taken.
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
        print("DECISION-2057 the nearest street's edge \(street) m away of \(streets)")
        XCTAssertGreaterThan(streets, 5, "Amagasaki's own base map")
        XCTAssertGreaterThan(street, 1, "on a street")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0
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
            stays += 1
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2057 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 250 m")
        XCTAssertEqual(gone.count, 1, "its own outline alone")
        XCTAssertLessThan(try XCTUnwrap(gone.map { hypot($0.x, $0.y) }.max()), 8, "its own outline")
        XCTAssertGreaterThan(stays, 100)
    }

    /// The real Hanshin Main Line runs 140 m north of it: bought, its track is
    /// laid clear of the castle, which stays standing.
    @MainActor
    func testItStandsBesideTheHanshinLine() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["hanshin:HS"], on: session)
        let landmark = Self.landmark, world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let place = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }.map { a, b in
            points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }.min() ?? .infinity
        print("DECISION-2057 the Hanshin Main Line bought: the nearest track \(track) m away")
        XCTAssertTrue(built.contains(landmark.id))
        XCTAssertGreaterThan(track, 50, "the line laid by the castle")
        XCTAssertLessThan(track, 250, "the line that passes it")
    }

    // MARK: -

    /// The gravel court, the lawn, the moat's water and its rim.
    private static let floors: Set = [Map3DPalette.plaza, Map3DPalette.embankment, Map3DPalette.water, Map3DPalette.concrete]

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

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
