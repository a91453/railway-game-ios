import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2498: the Taichung MRT's Jiushe (G3), Wenxin Chongde (G6) and
/// Jiuzhangli (G14) and Taiwan Railway's Fengyuan: as the studio passed them;
/// their feet in the ground wherever the game began; on their line's rails,
/// whichever way they are bought, with nothing in the trains' room, their
/// platforms beside the trains and none of the game's own building and
/// platforms in them; room under them for every street; of the real buildings
/// only their own not drawn again; and their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2498StationsTests: XCTestCase {
    /// A station, how it is bought, what the studio passed, and the edges of
    /// its platforms beside the tracks, metres east and north of its origin.
    private struct Halt: Sendable {
        let landmark: Map3DLandmarkRegistration
        let name: String
        let system: String
        let triangles: (near: Int, far: Int)
        /// How many of the map's buildings are its own, not drawn again.
        let own: Int
        let edges: [[SIMD2<Float>]]
        /// How far from its middle the streets and buildings are looked at.
        var reach: Float = 95
        /// The most of it cut away for the trains.
        var cut: Float = 0.0001
        /// How far its platforms are from the middle of the track of the
        /// trains that stop at them: what is nearer than a train is wide is
        /// cut away.
        var nearest = Map3DScene.Builder.stationCarHalf - 0.05, furthest: Float = 3.2
        /// Where the demo is begun: it lays Fengyuan's own tracks on the
        /// ground in a game begun there.
        var demo: String?
    }

    private static let halts = [
        Halt(landmark: Map3DJiusheMRTStation.registration, name: "舊社", system: "tmrt", triangles: (5_494, 2_392), own: 3,
             edges: [[.init(-40.02, -23.30), .init(3.48, -20.35), .init(39.18, -17.63)], [.init(-39.38, -35.13), .init(39.96, -30.16)]],
             cut: 0.0016, nearest: 1.8, furthest: 3.9),
        Halt(landmark: Map3DJiuzhangliMRTStation.registration, name: "九張犁", system: "tmrt", triangles: (5_500, 2_396), own: 3,
             edges: [[.init(-21.34, -19.55), .init(36.57, 19.06)], [.init(-15.02, -29.04), .init(42.89, 9.57)]]),
        Halt(landmark: Map3DWenxinChongdeStation.registration, name: "文心崇德", system: "tmrt", triangles: (8_440, 3_688), own: 5,
             edges: [[.init(-43.40, 25.67), .init(40.33, 15.03)], [.init(-44.75, 14.19), .init(39.07, 4.33)]],
             cut: 0.0045),
        Halt(landmark: Map3DFengyuanTRAStation.registration, name: "豐原", system: "tra_sched", triangles: (6_494, 2_846), own: 16,
             edges: [[.init(-76.28, -140.73), .init(-47.97, -83.89), .init(17.85, 45.09), .init(54.57, 116.62)],
                     [.init(-73.04, -142.36), .init(-0.96, 0.49), .init(57.13, 115.33)],
                     [.init(-64.43, -146.70), .init(7.77, -3.92), .init(66.16, 110.78)],
                     [.init(-60.64, -148.61), .init(-53.36, -135.26), .init(33.97, 36.96), .init(70.03, 108.83)]],
             reach: 170, cut: 0.0045, nearest: 1.6, demo: "栗林"),
    ]
    private static let metro = halts.filter { $0.system == "tmrt" }

    // MARK: - Read-only shared worlds and tiles

    private static var sharedWholeTaiwan: GameSession?
    private static var sharedBaseMap: BaseMapTiles?
    private static var sharedFootprints: FootprintTiles?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedWholeTaiwan = nil
            sharedBaseMap = nil
            sharedFootprints = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func wholeTaiwan() throws -> GameSession {
        if let sharedWholeTaiwan { return sharedWholeTaiwan }
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        sharedWholeTaiwan = session
        return session
    }

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let sharedBaseMap { return sharedBaseMap }
        let loaded = try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        sharedBaseMap = loaded
        return loaded
    }

    private static func footprintTiles() throws -> FootprintTiles {
        if let sharedFootprints { return sharedFootprints }
        let loaded = try FootprintTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_buildings.pmtiles"), options: .alwaysMapped))
        sharedFootprints = loaded
        return loaded
    }

    // MARK: - The models

    /// Every triangle kept, near and far in one box round the registered
    /// point, on the ground from their feet up; each under its station in the
    /// kit's catalogue; and the light of each after dark.
    func testTheModelsAreTheStudios() throws {
        for halt in Self.halts {
            let landmark = halt.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1)
            XCTAssertEqual(landmark.map, "taiwan", id)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? halt.triangles.near : halt.triangles.far, name)
                for (values, size) in [(model.vertices.map(\.x), landmark.size.x), (model.vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, name)
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.02, name)
                }
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).min()), 0, accuracy: 0.001, name)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, name)

                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(LandmarkMesh.curtain), [Map3DPalette.paneSky], name)
                XCTAssertTrue(model.vertices.allSatisfy { $0.layer != LandmarkMesh.curtain || abs($0.nz) < 0.5 }, "\(name): only upright panes")
                XCTAssertEqual(colours(Map3DVertex.floodlit), Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit), glass = Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)
                print("DECISION-2498 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(glass, 0.003, name)
                XCTAssertGreaterThan(lit, 0.01, name)
                XCTAssertLessThan(lit, 0.4, name)
            }
        }
    }

    // MARK: - Where they stand

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, and each stands on its
    /// line's rails, whole, with room under it for the streets.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        struct Step: Sendable { let halt: Int; let built: Bool; let rails: Float; let share: Float; let least: Float; let street: Float }

        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), tiles = try Self.baseMapTiles()
        let halts = Self.halts, feet = halts.map { Self.feet($0.landmark) }
        let steps = try Self.parallel(halts.count * 16) { job -> Step in
            let (idx, step) = (job / 16, job % 16), landmark = halts[idx].landmark
            let world = try Self.world(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            let least = feet[idx].map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
            let roads = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads.map(\.points)
            let street = Map3DWuriStationsTests.inspectStreets(landmark, &builder, place, roads: roads, reach: (halts[idx].reach, halts[idx].reach)).least
            return Step(halt: idx, built: built.contains(landmark.id), rails: place.rails?.drawn ?? .nan, share: place.share, least: least, street: street)
        }
        for (idx, halt) in halts.enumerated() {
            let id = halt.landmark.id, mine = steps.filter { $0.halt == idx }
            let rails = mine.map(\.rails), least = mine.map(\.least).min()!, cut = mine.map(\.share).max()!, street = mine.map(\.street).min()!
            print("DECISION-2498 \(id): feet \(least) m in the ground, \(cut) of it cut away, rails \(rails.min()!)-\(rails.max()!) over its foot, streets \(street) m")
            XCTAssertTrue(mine.allSatisfy(\.built), id)
            XCTAssertFalse(rails.contains { $0.isNaN }, "\(id): no rails under it")
            XCTAssertGreaterThan(rails.min()!, try XCTUnwrap(halt.landmark.station).minRailHeight + 0.2, "\(id): near too low to stand")
            XCTAssertGreaterThan(least, 0.5, "\(id): a foot in the air")
            XCTAssertLessThanOrEqual(cut, halt.cut, "\(id): cut away for the trains")
            XCTAssertGreaterThan(street, 4.6, "\(id): a street without room")
        }
    }

    func testBeforeAnythingIsBought() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for halt in Self.halts {
            try check(halt, "nothing", world: try Self.world(halt.landmark, east: 0, north: 0), heights: heights, railways: railways, bought: false)
        }
    }

    /// Each station by itself, as its pin's card sells it.
    func testBoughtByThemselves() throws {
        for halt in Self.halts {
            let session = try Self.wholeTaiwan().copy()
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(halt.name, in: halt.system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: halt.system)), session.message?.text ?? "")
            _ = session.kept()
            try check(halt, "the station alone", world: session.world, heights: session.heights, railways: session.railways, bought: true)
        }
    }

    /// The metro's three with the Green Line, in the game of all Taiwan and in
    /// one begun on the line. Taiwan Railway's line is not on sale (decision
    /// 2293); the demo lays it.
    func testWithTheGreenLine() throws {
        let session = try Self.wholeTaiwan().copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: session)
        _ = session.kept()
        let near = try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: near)
        _ = near.kept()
        for (session, label) in [(session, "the Green Line"), (near, "the Green Line, in a game begun on it")] {
            for halt in Self.metro {
                try check(halt, label, world: session.world, heights: session.heights, railways: session.railways, bought: true)
            }
        }
    }

    /// The demo's lines, Taiwan Railway's among them.
    func testInTheDemo() async throws {
        for halt in Self.halts {
            let session = try await Map3DStudioStationPlacementTests.demo(at: halt.demo ?? halt.name, in: halt.system, laid: true).kept()
            try check(halt, "the demo", world: session.world, heights: session.heights, railways: session.railways, bought: true)
        }
    }

    // MARK: - One station in one game

    private func check(_ halt: Halt, _ label: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?, bought: Bool) throws {
        let landmark = halt.landmark, name = "\(landmark.id), \(label)"
        let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        // Jiushe by itself is laid on the street: it stands as tall as it is.
        let rails = place.rails?.drawn ?? .nan
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: at.x, y: at.y, height: 0)
        let depth = Self.feet(landmark).map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        let gaps = halt.edges.map { Self.gaps(from: $0, to: place) }
        print("DECISION-2498 \(name): rails \(rails - landmark.sink) m over the street, \(rails) over its foot, cut \(place.share), moved \(place.centre.x - origin.x) \(origin.z - place.centre.z), feet \(depth) m in the ground, the platforms \(gaps) m from their tracks' middles")
        XCTAssertLessThanOrEqual(place.share, halt.cut, "\(name): cut away for the trains")
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.01, "\(name): m² in the trains' room")
        }
        XCTAssertGreaterThan(depth, 0.5, "\(name): a foot in the air")
        XCTAssertLessThanOrEqual(hypot(place.centre.x - origin.x, place.centre.z - origin.z), (landmark.station?.maxShift ?? 0) + 0.01, "\(name): moved across")
        for gap in gaps { XCTAssertGreaterThan(gap.lowerBound, halt.nearest, "\(name): a train against the platform") }
        XCTAssertLessThan(gaps.map(\.upperBound).min()!, halt.furthest, "\(name): no platform beside a train")

        // The game's station it stands for: its own, and none beside it.
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        XCTAssertEqual(games.map(\.name), bought ? [halt.name] : [], name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            if place.rails == nil { continue }
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")

        // The streets under it, and the real buildings round it.
        let roads = Map3DBaseMap(tiles: try Self.baseMapTiles(), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads.map(\.points)
        let (under, least) = Map3DWuriStationsTests.inspectStreets(landmark, &builder, place, roads: roads, reach: (halt.reach, halt.reach))
        let buildings = Map3DFootprints(tiles: try Self.footprintTiles(), frame: frame, region: builder.region).buildings
        let (gone, drawn, conflict) = Map3DWuriStationsTests.inspectBuildings(landmark, &builder, place, frame, buildings: buildings, limit: halt.reach + 55)
        print("DECISION-2498 \(name): streets under it at \(under) places, \(least) m; buildings gone \(gone), drawn \(drawn)")
        XCTAssertGreaterThan(least, 4.6, "\(name): a street without room")
        XCTAssertNil(conflict, "\(name): a building in it")
        XCTAssertGreaterThan(drawn, 20, name)
        XCTAssertEqual(gone.count, halt.own, "\(name): \(gone)")
        for spot in landmark.keeps {
            let kept = buildings.compactMap { building -> SIMD2<Float>? in
                let ring = building.rings[0].map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x - origin.x, origin.z - $0.z) }
                return Map3DWuriStationsTests.inside(SIMD2(spot.east, spot.north), ring) ? ring.reduce(.zero, +) / Float(ring.count) : nil
            }
            XCTAssertEqual(kept.count, 1, "\(name): no neighbour at \(spot)")
            XCTAssertFalse(kept.contains { gone.contains($0) }, "\(name): the neighbour at \(spot) not drawn")
        }
    }

    nonisolated private static func feet(_ landmark: Map3DLandmarkRegistration) -> [Map3DVertex] {
        [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
    }

    nonisolated private static func gaps(from edge: [SIMD2<Float>], to place: Map3DScene.Builder.StationLandmarkPlace) -> ClosedRange<Float> {
        var least = Float.infinity, most: Float = 0
        for (a, b) in zip(edge, edge.dropFirst()) {
            let len = hypot(b.x - a.x, b.y - a.y)
            for step in 0...Int(len) {
                let p = a + (b - a) * (Float(step) / len), at = Map3DPoint(place.centre.x + p.x, 0, place.centre.z - p.y)
                let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
                (least, most) = (min(least, gap), max(most, gap))
            }
        }
        return least...max(least, most)
    }

    nonisolated private static func built(
        _ landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil, shared: Map3DSharedBuild? = nil
    ) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try frame ?? XCTUnwrap(RealWorldFrame(world: world)), snapshot = snapshot ?? world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: heights)
        if let shared { builder.shared = shared }
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realTrackLines = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return (builder, built)
    }

    nonisolated private static func world(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        try Map3DWuriStationsTests.parallel(count, work)
    }
}
