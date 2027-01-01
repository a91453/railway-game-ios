import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2044: Rinku Gate Tower beside Rinku Town station, the studio's
/// model: over the very ground it was surveyed on, the passage through its
/// convention centre open; in the ground all round wherever the game began;
/// its own outline alone taken from the map; standing beside JR's and
/// Nankai's airport lines once they are bought.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DRinkuGateTowerTests: XCTestCase {
    private static let landmark = Map3DRinkuGateTower.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// The studio's origin, from which it measured everything, and its
    /// datum there over the model's foot.
    private static let origin = (latitude: 34.41131, longitude: 135.29986)
    private static let datum: Float = 2
    private static let jr = ["jrwest:R", "jrwest:S", "jrwest:HRK"]
    private static let nankai = ["nankai:NK", "nankai:NKA"]

    // MARK: - Shared purchases, parallel 3D checks, and teardown (decision 2542)

    private typealias Crew = Map3DFarViewTests.Crew

    private struct NearModelData: Sendable {
        let points: [SIMD2<Float>]
        let bodyHalf: (x: Float, y: Float)
    }

    private struct BoughtMeasurement: Sendable {
        let order: [String]
        let stands: Bool
        let track: Float
        let platform: Float
        let bodyIsClear: Bool
        let boxIsClear: Bool
    }

    private final class ShiftCache: @unchecked Sendable {
        private let lock = NSLock()
        private var shift: (east: Float, north: Float)?
        private var testsRun = 0

        func recordTestStart() -> Int {
            lock.withLock {
                testsRun += 1
                return testsRun
            }
        }

        func getTestsRun() -> Int { lock.withLock { testsRun } }

        func getShift(_ make: () throws -> (east: Float, north: Float)) throws -> (east: Float, north: Float) {
            if let existing = lock.withLock({ shift }) { return existing }
            let computed = try make()
            return lock.withLock {
                if let existing = shift { return existing }
                shift = computed
                return computed
            }
        }

        func clear() {
            lock.withLock {
                shift = nil
                testsRun = 0
            }
        }
    }

    private static let shiftCache = ShiftCache()
    @MainActor private static var boughtGames: KansaiBoughtGames?
    @MainActor private static var activeCrew: Crew?
    @MainActor private static var cachedNearData: NearModelData?

    @MainActor
    private static let opening = KansaiBoughtGames.Opening(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
    @MainActor
    private static let jrPlan = KansaiBoughtGames.Plan.lines(jr, opening)
    @MainActor
    private static let nankaiPlan = KansaiBoughtGames.Plan.lines(nankai, opening)
    @MainActor
    private static let jrNankaiPlan = KansaiBoughtGames.Plan.lines(jr + nankai, opening)
    @MainActor
    private static let nankaiJrPlan = KansaiBoughtGames.Plan.lines(nankai + jr, opening)

    @MainActor
    private static func games() -> KansaiBoughtGames {
        if let boughtGames { return boughtGames }
        let made = KansaiBoughtGames([jrPlan, nankaiPlan, jrNankaiPlan, nankaiJrPlan])
        boughtGames = made
        return made
    }

    @MainActor
    private static func nearData() -> NearModelData {
        if let cachedNearData { return cachedNearData }
        let near = landmark.model(full: true)
        let data = NearModelData(
            points: Array(Set(near.vertices.map { SIMD2($0.x, $0.y) })),
            bodyHalf: Map3DHongKongLandmark.body(of: near)
        )
        cachedNearData = data
        return data
    }

    override func setUp() {
        super.setUp()
        _ = Self.shiftCache.recordTestStart()
    }

    override class func tearDown() {
        shiftCache.clear()
        MainActor.assumeIsolated {
            activeCrew?.end()
            activeCrew = nil
            boughtGames?.end()
            boughtGames = nil
            cachedNearData = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, though it is registered 4.2 m from the
    /// studio's origin; its cap 256.10 m up, its windows glass.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 2_598), (false, 1_090)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum) }
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), -52.02, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), 49.32, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).min()), -52.33, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.y).max()), 44.48, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), -2, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), 256.10, accuracy: 0.011)
            let glass = model.vertices.filter { $0.layer == LandmarkMesh.curtain }
            XCTAssertEqual(Set(glass.map(\.color)), [Map3DPalette.tunnelLining, Map3DPalette.paneSky])
            // The rectangle the track keeps clear of holds all of it.
            let body = try XCTUnwrap(Self.landmark.body).map { SIMD2($0.x, $0.y) }
            for (a, b) in zip(body, body.dropFirst() + body.prefix(1)) {
                let along = b - a
                let least = model.vertices.map { (along.x * ($0.y - a.y) - along.y * ($0.x - a.x)) / (along * along).sum().squareRoot() }.min()
                XCTAssertGreaterThan(try XCTUnwrap(least), -0.02, "outside its body")
            }
        }
    }

    /// The raised footway (way 397457309) goes through the convention
    /// centre: nothing of either model is in the 3 m it needs, from 6.1 to
    /// 11.9 m up, and the building is over it.
    func testTheFootwayGoesThroughIt() throws {
        let shift = try Self.shift()
        let ends = [SIMD2<Float>(-8.27, 42.79), SIMD2(-58.44, -12.28)].map { $0 - SIMD2(shift.east, shift.north) }
        let way = ends[1] - ends[0], length = (way * way).sum().squareRoot(), side = SIMD2(-way.y, way.x) / length
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            for across in stride(from: Float(-1.5), through: 1.5, by: 0.25) {
                let from = ends[0] + side * across, to = ends[1] + side * across
                for height in stride(from: Float(6.1), through: 11.9, by: 0.2) {
                    let up = height + Self.datum
                    XCTAssertEqual(Self.crossings(model, SIMD3(from.x, from.y, up), SIMD3(to.x, to.y, up)), 0, "\(full) \(across) \(height)")
                }
            }
            let over = Self.datum + 14
            XCTAssertGreaterThan(Self.crossings(model, SIMD3(ends[0].x, ends[0].y, over), SIMD3(ends[1].x, ends[1].y, over)), 0)
        }
    }

    /// From each of Kansai's beginnings, its foot, near and far, is in the
    /// ground, a metre and a half out from it too, and the ground is no more
    /// than a hand over its floor anywhere.
    func testItStandsInTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            var least = Float.infinity, most = -Float.infinity
            for full in [true, false] {
                let feet = Self.landmark.model(full: full).vertices.filter { $0.z < 0.011 }
                XCTAssertGreaterThanOrEqual(feet.count, 8)
                for p in feet {
                    let over = builder.steadyGround(x: p.x, z: -p.y) - foot
                    most = max(most, over)
                    least = min(least, over)
                    for step in 0..<8 {
                        let turn = Float(step) * Float.pi / 4
                        least = min(least, builder.steadyGround(x: p.x + 1.5 * cos(turn), z: -(p.y + 1.5 * sin(turn))) - foot)
                    }
                }
            }
            print("DECISION-2044 beginning \(start): its foot \(least) to \(most) m in the ground")
            XCTAssertGreaterThan(least, 1, "beginning \(start)")
            XCTAssertLessThan(most - Self.datum, 0.5, "beginning \(start): the ground over its floor")
        }
    }

    /// No street runs through it; its own outline (way 438088179) is not
    /// drawn again and no other building is taken.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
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
        print("DECISION-2044 the nearest street's edge \(street) m away")
        XCTAssertGreaterThan(street, 0, "on a street")
        XCTAssertLessThan(street, 100, "the streets round it")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard ring.contains(where: { hypot($0.x, $0.z) < 200 }) else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2044 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 1)
        XCTAssertLessThan(try XCTUnwrap(gone.map { hypot($0.x, $0.y) }.max()), 20, "its own outline")
        XCTAssertGreaterThan(stays, 0)
        XCTAssertGreaterThan(neighbour, 5, "a building beside it")
    }

    /// JR's airport lines bought: their tracks and Rinku Town's platforms
    /// are laid along its back, clear of it, and it stands. (The box round
    /// it east and north reaches over them: without `body` it would go.)
    @MainActor
    func testItStandsBesideJRsAirportLines() throws {
        let game = try Self.games().game(Self.jrPlan, ahead: Self.shiftCache.getTestsRun() > 1)
        game.checkBought(Self.jr)
        let m = try Self.measureBought(order: Self.jr, world: game.session.world, heights: game.session.heights, railways: game.session.railways, near: Self.nearData()) { false }
        print("DECISION-2044 \(m.order): stands \(m.stands), the nearest track \(m.track) m, the nearest platform's edge \(m.platform) m or more away")
        XCTAssertTrue(m.stands)
        XCTAssertGreaterThan(m.track, 4, "the trains' room")
        XCTAssertLessThan(m.track, 60, "the lines beside it")
        XCTAssertGreaterThan(m.platform, 1)
        XCTAssertFalse(m.boxIsClear, "the measure: the box round it reaches over the tracks")
    }

    /// Nankai's Airport Line stands an island off JR's at Rinku Town, as
    /// the real one does (decision 2049), so whichever is bought first the
    /// tower stands beside them, no train through it.
    @MainActor
    func testItStandsBesideNankaisAirportLine() throws {
        let entries: [(order: [String], plan: KansaiBoughtGames.Plan)] = [
            (Self.nankai, Self.nankaiPlan),
            (Self.jr + Self.nankai, Self.jrNankaiPlan),
            (Self.nankai + Self.jr, Self.nankaiJrPlan),
        ]
        let games = try Self.games().games(entries.map(\.plan))
        for (entry, game) in zip(entries, games) { game.checkBought(entry.order) }
        let near = Self.nearData()
        let crew = Crew()
        Self.activeCrew = crew
        defer {
            crew.end()
            if Self.activeCrew === crew { Self.activeCrew = nil }
        }
        let jobs = zip(entries, games).map { entry, game in
            let world = game.session.world, heights = game.session.heights, railways = game.session.railways, order = entry.order
            return crew.job { isCancelled in
                try Self.measureBought(order: order, world: world, heights: heights, railways: railways, near: near, isCancelled: isCancelled)
            }
        }
        for job in jobs {
            let m = try job.get()
            print("DECISION-2044 \(m.order): stands \(m.stands), the nearest track \(m.track) m, the nearest platform's edge \(m.platform) m or more away")
            XCTAssertTrue(m.stands, "\(m.order)")
            XCTAssertTrue(m.bodyIsClear, "\(m.order)")
            XCTAssertGreaterThan(m.track, 4, "\(m.order): the trains' room")
            XCTAssertGreaterThan(m.platform, 1, "\(m.order)")
        }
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

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        try shiftCache.getShift {
            let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
            let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground)))
            let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
            let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
        }
    }

    /// How many of `model`'s triangles the straight line from `a` to `b`
    /// goes through.
    private static func crossings(_ model: LandmarkMesh, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Int {
        func cross(_ p: SIMD3<Float>, _ q: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3(p.y * q.z - p.z * q.y, p.z * q.x - p.x * q.z, p.x * q.y - p.y * q.x)
        }
        let way = b - a
        return stride(from: 0, to: model.indices.count - 2, by: 3).count { at in
            let corner = (0..<3).map { k in model.vertices[Int(model.indices[at + k])] }.map { SIMD3($0.x, $0.y, $0.z) }
            let one = corner[1] - corner[0], two = corner[2] - corner[0], p = cross(way, two), scale = (one * p).sum()
            guard abs(scale) > 1e-6 else { return false }
            let from = a - corner[0], u = (from * p).sum() / scale, q = cross(from, one), v = (way * q).sum() / scale, t = (two * q).sum() / scale
            return u >= 0 && v >= 0 && u + v <= 1 && t >= 0 && t <= 1
        }
    }

    /// The scene round it with `order` bought: whether it stands, how far
    /// its near model is from the nearest track and platform's edge
    /// (metres), and whether its body, and the box round it, are clear.
    /// Runs ``Map3DStationLandmarksTests/built(round:world:heights:railways:reach:)``
    /// step for step off the main actor.
    private static func measureBought(
        order: [String],
        world: GameWorld,
        heights: HeightGrid?,
        railways: RealRailways?,
        near: NearModelData,
        isCancelled: () -> Bool
    ) throws -> BoughtMeasurement {
        func checkCancel() throws { if isCancelled() { throw CancellationError() } }
        try checkCancel()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let reach = 500 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world, heights: heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        try checkCancel()
        _ = builder.addTrack(snapshot)
        let realTrains = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        try checkCancel()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        try checkCancel()
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        try checkCancel()

        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let points = near.points.map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        func nearest(_ line: [Map3DPoint]) -> Float {
            zip(line, line.dropFirst()).map { a, b in
                points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
            }.min() ?? .infinity
        }
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.map { nearest($0.points) }.min() ?? .infinity
        let platform = builder.state.platforms.laidPlatforms.filter { $0.structure != .tunnel }
            .map { nearest($0.line) - abs($0.offset) - $0.width / 2 }.min() ?? .infinity
        let body = try XCTUnwrap(landmark.body).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        let box = LandmarkMesh.corners(near.bodyHalf, origin: centre, rotation: 0)
        let stands = built.contains(landmark.id)
        return BoughtMeasurement(
            order: order,
            stands: stands,
            track: track,
            platform: platform,
            bodyIsClear: builder.isClearOfTrack(body),
            boxIsClear: builder.isClearOfTrack(box)
        )
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
