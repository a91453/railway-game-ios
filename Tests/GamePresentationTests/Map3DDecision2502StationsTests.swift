import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2502: the Taichung MRT's Wenhua Senior High School (G8), Wenxin
/// Yinghua (G8a), Shui-an Temple (G10) and Wenxin Forest Park (G10a) and
/// Taiwan Railway's Wuquan: as the studio passed them; their feet in the
/// ground wherever the game began; on their line's rails, whichever way they
/// are bought, with nothing in the trains' room, their platforms beside the
/// trains and none of the game's own building and platforms in them; room
/// under them for every street; of the real buildings only their own not drawn
/// again; and their light after dark. (`Map3DLandmarkRegistryTests` holds their
/// hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2502StationsTests: XCTestCase {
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
        /// Where the demo is begun: it lays Shui-an Temple's own tracks under
        /// the ground in a game begun there.
        var demo: String?
    }

    private static let halts = [
        Halt(landmark: Map3DWenhuaHighSchoolStation.registration, name: "文華高中", system: "tmrt", triangles: (8_488, 3_720), own: 3,
             edges: [[.init(-40.88, -16.51), .init(37.78, 10.00)], [.init(-37.68, -26.09), .init(40.95, 0.49)]],
             cut: 0.012),
        Halt(landmark: Map3DWenxinYinghuaStation.registration, name: "文心櫻花", system: "tmrt", triangles: (8_452, 3_704), own: 3,
             edges: [[.init(-33.72, -26.77), .init(26.49, 25.91)], [.init(-26.74, -34.74), .init(33.47, 17.94)]],
             furthest: 3.7),
        Halt(landmark: Map3DShuianTempleStation.registration, name: "水安宮", system: "tmrt", triangles: (6_476, 2_842), own: 3,
             edges: [[.init(19.09, -40), .init(19.73, 40)], [.init(31.70, -40), .init(32.34, 40)]],
             cut: 0.002, demo: "豐樂公園"),
        Halt(landmark: Map3DWenxinForestParkStation.registration, name: "文心森林公園", system: "tmrt", triangles: (8_470, 3_684), own: 2,
             edges: [[.init(11.50, -38), .init(11.88, 38)], [.init(22.60, -38), .init(22.98, 38)]], demo: "豐樂公園"),
        Halt(landmark: Map3DWuquanStation.registration, name: "五權", system: "tra_sched", triangles: (3_142, 1_410), own: 1,
             edges: [[.init(-85.75, -33.75), .init(81.43, 43.10)], [.init(-81.31, -43.37), .init(85.75, 33.74)]], reach: 125),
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
                print("DECISION-2502 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(glass, 0.003, name)
                XCTAssertGreaterThan(lit, 0.01, name)
                XCTAssertLessThan(lit, 0.4, name)
            }
        }
    }

    // MARK: - Where they stand

    /// From afar a landmark is drawn in pieces, the small ones left out as
    /// a house as small is, the most of it always there: the five, and
    /// landmarks all of whose pieces are smaller than the farthest view draws.
    func testFromAfarTheirPiecesGoByTheirOwnSize() throws {
        let small = try ["yehliu-queens-head", "tw-luce-chapel", "kansai-kyoto-toji-pagoda", "hk-wong-tai-sin-gate"].map {
            try XCTUnwrap(Map3DLandmarkRegistry.registration($0), $0)
        }
        for landmark in Self.halts.map(\.landmark) + small {
            let whole = landmark.model(full: false).placed(origin: .zero, ground: 0, rotation: 0)
            let parts = whole.bySize(heightShare: Map3DFarDetail.heightSeen)
            XCTAssertEqual(parts.map(\.mesh.triangleCount).reduce(0, +), whole.triangleCount, landmark.id)
            XCTAssertEqual(parts.map(\.rank), parts.map(\.rank).sorted(by: >), landmark.id)
            let always = parts.filter { $0.rank == Map3DFarDetail.always }
            XCTAssertGreaterThanOrEqual(always.map(\.mesh.areaFromAbove).reduce(0, +), whole.areaFromAbove * 0.899, landmark.id)
        }
        for halt in Self.halts {
            let whole = halt.landmark.model(full: false).placed(origin: .zero, ground: 0, rotation: 0)
            let parts = whole.bySize(heightShare: Map3DFarDetail.heightSeen)
            // The level the city is heaviest at (11.3 m), and the farthest.
            for size in [Float(11.3), 32] {
                let drawn = parts.filter { $0.rank >= Map3DFarDetail.rank(size: size) }.map(\.mesh.triangleCount).reduce(0, +)
                print("DECISION-2502 \(halt.name): \(drawn) of \(whole.triangleCount) far triangles drawn where the smallest is \(size) m")
                XCTAssertLessThan(drawn, whole.triangleCount * 9 / 10, halt.name)
            }
        }
    }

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
            print("DECISION-2502 \(id): feet \(least) m in the ground, \(cut) of it cut away, rails \(rails.min()!)-\(rails.max()!) over its foot, streets \(street) m")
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

    /// The metro's four with the Green Line, in the game of all Taiwan and in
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
        let rails = place.rails?.drawn ?? .nan
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: at.x, y: at.y, height: 0)
        let depth = Self.feet(landmark).map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        let gaps = halt.edges.map { Self.gaps(from: $0, to: place) }
        print("DECISION-2502 \(name): rails \(rails - landmark.sink) m over the street, \(rails) over its foot, cut \(place.share), moved \(place.centre.x - origin.x) \(origin.z - place.centre.z), feet \(depth) m in the ground, the platforms \(gaps) m from their tracks' middles")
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
        print("DECISION-2502 \(name): streets under it at \(under) places, \(least) m; buildings gone \(gone), drawn \(drawn)")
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
