import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2226: JR Yufuin Station with its foot bath, the studio's model:
/// as it was passed and where it was surveyed; its feet in the ground and
/// its paving out of it wherever the game began; only its own outline not
/// drawn again, no street through it; the Kyudai Main Line's real first
/// track clear of it, and a player's station there taking its building and
/// its platform. (`Map3DLandmarkRegistryTests` holds its hashes, size
/// and budgets.)
@MainActor
final class Map3DYufuinStationTests: XCTestCase {
    private static let landmark = Map3DYufuinStation.registration
    /// The forecourt's 0 over the model's foot.
    private static let base: Float = 2
    /// The Kyudai Main Line's first track past the station, north to south
    /// (OpenStreetMap's way 24461701, ODbL).
    private static let track = [
        (33.2636247, 131.3538836), (33.2633772, 131.3542289), (33.2633006, 131.3543292), (33.2632138, 131.3544304),
        (33.2630364, 131.3546194), (33.2629099, 131.3547372), (33.2627849, 131.3548419), (33.2626658, 131.3549382),
        (33.2625436, 131.3550289), (33.2623895, 131.3551390), (33.2622581, 131.3552304), (33.2620933, 131.3553285),
        (33.2619347, 131.3554097), (33.2618194, 131.3554632), (33.2617482, 131.3554962),
    ]

    /// Every triangle kept, each model within two centimetres of where the
    /// studio measured it, and only its upright panes glass.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.fukuoka.packFolder)
        XCTAssertEqual(Set(landmark.palette).count, 13, "the studio's thirteen materials keep apart")
        for (full, triangles) in [(true, 4_228), (false, 1_816)] {
            let model = landmark.model(full: full), name = full ? "near" : "far"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), name)
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map { $0.z - Self.base }
            for (found, wanted) in [(east.min(), -27.03), (east.max(), 27.12), (north.min(), -35.66), (north.max(), 35.67),
                                    (up.min(), -2), (up.max(), 12)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky }, name)
        }
    }

    /// From each of Kyushu's beginnings every foot of it is well in the
    /// ground, and the ground is over none of its paving, its platform or
    /// the foot bath's floor.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark
        let ground = try FukuokaRailwaysTests.ground()
        for start in ground.layout.starts.indices {
            var world = GameWorld.newOverseasGame(ground, start: start)
            try world.mapGround()
            var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: ground.heights)
            XCTAssertTrue(built.contains(landmark.id))
            let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: try XCTUnwrap(RealWorldFrame(world: world)))
            XCTAssertNil(place.rails, "nothing laid")
            for full in [true, false] {
                let model = landmark.model(full: full)
                let feet = model.vertices.filter { $0.z < 0.01 }.map {
                    builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground
                }
                let floors = Self.floors(of: model).map { at in
                    (over: builder.drawnGround(x: place.centre.x + at.x, z: place.centre.z - at.y) - place.ground - at.z, at: at)
                }
                XCTAssertGreaterThan(floors.count, 500)
                let least = try XCTUnwrap(feet.min()), worst = try XCTUnwrap(floors.max { $0.over < $1.over })
                let highest = try XCTUnwrap(floors.min { $0.over < $1.over })
                print("DECISION-2226 start \(start) \(full ? "near" : "far"): foot \(place.ground) m, feet \(least) to \(feet.max() ?? 0) m in the ground, "
                      + "the ground \(worst.over) m over its floor at \(worst.at), \(highest.over) m at \(highest.at)")
                XCTAssertGreaterThan(least, 1, "in the air")
                XCTAssertLessThan(worst.over, 0, "its paving in the ground at \(worst.at)")
            }
        }
    }

    /// Of the map's buildings only its own outline is not drawn again; every
    /// neighbour is, and no street on the ground runs through it.
    func testOnTheMap() throws {
        let landmark = Self.landmark, ground = try FukuokaRailwaysTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: ground.heights)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame).centre
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let edges = Self.edges(landmark.model(full: true), at: centre)
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [(area: Float, east: Float, north: Float)] = [], drawn = 0, nearest = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let sides = Array(zip(ring, ring.dropFirst() + ring.prefix(1)))
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x - centre.x, middle.z - centre.z) < 200 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard triangles(alone) > placed else {
                let area = abs(sides.reduce(Float(0)) { $0 + $1.0.x * $1.1.z - $1.1.x * $1.0.z }) / 2
                gone.append((area, middle.x - centre.x, centre.z - middle.z))
                continue
            }
            drawn += 1
            nearest = min(nearest, sides.map { Self.apart(edges, $0.0, $0.1) }.min() ?? .infinity)
        }
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                street = min(street, Self.apart(edges, Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z))) - half)
            }
        }
        print("DECISION-2226 not drawn \(gone), \(drawn) drawn, the nearest \(nearest) m from it, the nearest street's edge \(street) m")
        XCTAssertEqual(gone.count, 1, "way 411437588 only")
        XCTAssertGreaterThan(drawn, 20)
        XCTAssertGreaterThan(nearest, 1, "a neighbour in it")
        XCTAssertGreaterThan(street, 0, "a street in it")
    }

    /// The Kyudai Main Line's first track, which is not on sale, laid where
    /// it really runs: not a corner of it in a car's room.
    func testTheRealTrackRunsClearOfIt() throws {
        let landmark = Self.landmark, ground = try FukuokaRailwaysTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: ground.heights)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let line = Self.track.map { at -> Map3DPoint in
            let spot = frame.worldPosition(latitude: at.0, longitude: at.1)
            var point = builder.point(x: spot.x, y: spot.y, height: 0)
            point.y = place.ground + Self.base
            return point
        }
        var room = Map3DTrainRoom()
        room.add(line: line, half: Map3DScene.Builder.stationCarHalf, above: Map3DTrainRoom.trackAbove, ground: 0, below: 0.3)
        for full in [true, false] {
            let model = landmark.model(full: full), edges = Self.edges(model, at: place.centre)
            let clear = zip(line, line.dropFirst()).map { Self.apart(edges, $0.0, $0.1) }.min() ?? 0
            let inside = room.intrusion(of: place.stood(model))
            print("DECISION-2226 \(full ? "near" : "far"): the real first track \(clear) m from it, \(inside) m² of it in a car's room")
            XCTAssertGreaterThan(clear, Map3DScene.Builder.stationCarHalf)
            XCTAssertLessThan(clear, 4, "its platform beside the track")
            XCTAssertEqual(inside, 0, accuracy: 0.001)
        }
    }

    /// A player's own line laid along that track, with a stop at the
    /// station: it stands where it was with its own platform and foot bath
    /// whole, nothing of it in the trains' room, and the stop has neither a
    /// platform nor a building of the game's.
    func testAPlayersStationBesideIt() throws {
        let landmark = Self.landmark
        let session = try Map3DStationLandmarksTests.fukuokaSessionBuying(round: landmark, coverTiles: true, bundles: [])
        var world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(latitude: 33.2627849, longitude: 131.3548419), axis = 328.109 * Double.pi / 180
        func spot(_ along: Double) -> PlanPoint {
            PlanPoint(x: Int64((middle.x + sin(axis) * along * metre).rounded()), y: Int64((middle.y - cos(axis) * along * metre).rounded()))
        }
        let line = stride(from: -200.0, through: 200, by: 10).map(spot)
        try world.readGround(under: line, from: session.heights)
        let level = try XCTUnwrap(world.groundHeight(at: spot(0)))
        let ends = try [line[0], line[line.count - 1]].map { try world.buildTrackNode(at: WorldCoordinate(x: $0.x, y: $0.y, z: level)) }
        let edge = try world.buildTrackEdge(from: ends[0], to: ends[1])
        let stop = try world.buildStation(named: "由布院", at: spot(0)).id
        try world.addTrackPlatform(stop, on: edge, from: Int64(150 * metre), to: Int64(250 * metre))
        let snapshot = world.railwaySnapshot()
        var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let near = place.room.intrusion(of: place.mesh(landmark.model(full: true))), far = place.room.intrusion(of: place.mesh(landmark.model(full: false)))
        print("DECISION-2226 a player's stop: \(place.intrusion) m² (\(place.share * 100) %) cut, stands \(place.stands), left \(near), \(far), "
              + "under \(builder.state.stations.underStationLandmarks.contains(stop)), roofed \(builder.state.stations.shellRoofed.contains(stop)), "
              + "platforms \(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.count)")
        XCTAssertTrue(place.stands)
        XCTAssertTrue(built.contains(landmark.id))
        XCTAssertNil(place.rails)
        XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "moved")
        XCTAssertLessThan(near, 0.01)
        XCTAssertLessThan(far, 0.01)
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop))
        XCTAssertLessThan(place.share, 0.001, "its platform cut away")
        XCTAssertTrue(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty)
        XCTAssertTrue(builder.state.stations.houseFootprints.allSatisfy { footprint in
            !place.plan.covers(footprint.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(footprint.count)))
        }, "the game's station building in it")
    }

    // MARK: -

    /// Spots half a metre apart on its floors: the lowest level face over
    /// each that is over its foot and under its roofs (the forecourt, the
    /// platform, the foot bath's floor).
    private static func floors(of model: LandmarkMesh) -> [SIMD3<Float>] {
        var lowest: [SIMD2<Int32>: Float] = [:]
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard t.allSatisfy({ $0.nz > 0.99 && $0.z > 0.5 && $0.z < base + 1.5 }) else { continue }
            let (a, b, c) = (t[0], t[1], t[2]), area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            guard abs(area) > 1e-4 else { continue }
            let xs = t.map(\.x), ys = t.map(\.y)
            for i in Int32((xs.min()! * 2).rounded(.up))...max(Int32((xs.min()! * 2).rounded(.up)), Int32((xs.max()! * 2).rounded(.down))) {
                for j in Int32((ys.min()! * 2).rounded(.up))...max(Int32((ys.min()! * 2).rounded(.up)), Int32((ys.max()! * 2).rounded(.down))) {
                    let x = Float(i) / 2, y = Float(j) / 2
                    let v = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area, w = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
                    guard v >= 0, w >= 0, v + w <= 1 else { continue }
                    lowest[SIMD2(i, j)] = min(lowest[SIMD2(i, j)] ?? .infinity, a.z + (b.z - a.z) * v + (c.z - a.z) * w)
                }
            }
        }
        return lowest.map { SIMD3(Float($0.key.x) / 2, Float($0.key.y) / 2, $0.value) }
    }

    /// The model's edges on the ground, each once.
    private static func edges(_ model: LandmarkMesh, at centre: Map3DPoint) -> [(Map3DPoint, Map3DPoint)] {
        var seen = Set<[Int32]>(), edges: [(Map3DPoint, Map3DPoint)] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            for (a, b) in [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])] {
                let ends = [[a.x, a.y], [b.x, b.y]].map { $0.map { Int32(($0 * 100).rounded()) } }.sorted { $0.lexicographicallyPrecedes($1) }
                guard ends[0] != ends[1], seen.insert(ends.flatMap { $0 }).inserted else { continue }
                edges.append((Map3DPoint(centre.x + a.x, 0, centre.z - a.y), Map3DPoint(centre.x + b.x, 0, centre.z - b.y)))
            }
        }
        return edges
    }

    /// How far `a` to `b` is from the nearest of `edges` on the ground, 0
    /// where it crosses one.
    private static func apart(_ edges: [(Map3DPoint, Map3DPoint)], _ a: Map3DPoint, _ b: Map3DPoint) -> Float {
        func side(_ p: Map3DPoint, _ q: Map3DPoint, _ r: Map3DPoint) -> Float { (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x) }
        var least = Float.infinity
        for (c, d) in edges {
            // Too far off to matter: 40 m between their boxes.
            guard max(min(a.x, b.x) - max(c.x, d.x), min(c.x, d.x) - max(a.x, b.x)) < 40,
                  max(min(a.z, b.z) - max(c.z, d.z), min(c.z, d.z) - max(a.z, b.z)) < 40 else { continue }
            if side(a, b, c) * side(a, b, d) < 0, side(c, d, a) * side(c, d, b) < 0 { return 0 }
            least = min(least, Map3DScene.Builder.distance(a, c, d), Map3DScene.Builder.distance(b, c, d),
                        Map3DScene.Builder.distance(c, a, b), Map3DScene.Builder.distance(d, a, b))
        }
        return least
    }
}
