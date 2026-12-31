import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2312: Taiwan Railway's Songzhu and the Taichung MRT's (G04)
/// 120 m to the north-west, the studio's two models on their viaducts and the
/// bridge between them: as they were passed; their feet in the ground
/// wherever the game began; each on its own line's rails, whichever is
/// bought, with none of the game's own buildings and platforms in either; and
/// the metro's bridge meeting Taiwan Railway's landing floor to floor and
/// roof to roof, its other end still under its own station house.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DSongzhuStationsTests: XCTestCase {
    private static let tra = Map3DSongzhuTRAStation.registration
    private static let mrt = Map3DSongzhuMRTStation.registration

    // MARK: - Read-only shared origin scene and map tiles (decision 2467)

    private struct OriginScene {
        let world: GameWorld
        let builder: Map3DScene.Builder
        let built: Set<String>
        let snapshot: RailwaySnapshot
        let frame: RealWorldFrame
    }

    private static var sharedOrigin: OriginScene?
    private static var sharedBaseMap: BaseMapTiles?
    private static var sharedFootprints: FootprintTiles?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedOrigin = nil
            sharedBaseMap = nil
            sharedFootprints = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func originScene() throws -> OriginScene {
        if let sharedOrigin { return sharedOrigin }
        let world = try world(east: 0, north: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let (builder, built) = try buildScene(round: mrt, world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                              railways: try BundledRealData.railways(), snapshot: snapshot, frame: frame)
        let made = OriginScene(world: world, builder: builder, built: built, snapshot: snapshot, frame: frame)
        sharedOrigin = made
        return made
    }

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let sharedBaseMap { return sharedBaseMap }
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let loaded = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        sharedBaseMap = loaded
        return loaded
    }

    private static func footprintTiles() throws -> FootprintTiles {
        if let sharedFootprints { return sharedFootprints }
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let loaded = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        sharedFootprints = loaded
        return loaded
    }

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright panes are
    /// glass.
    func testTheModelsAreTheStudios() throws {
        for (landmark, counts, box) in [
            (Self.tra, (8_800, 3_928), [-24.88, 23.56, -94, 113.34, 0, 21.04]),
            (Self.mrt, (8_856, 3_900), [-45.65, 50.48, -55.38, 46.09, 0, 31.04]),
        ] as [(Map3DLandmarkRegistration, (Int, Int), [Float])] {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? counts.0 : counts.1, name)
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()], box) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
                }
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
                XCTAssertFalse(glass.isEmpty, name)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.5 }, name)
            }
        }
    }

    /// The seam's ends are corners of both models' floors and the roof's
    /// height is both roofs'; the metro's part that goes with Taiwan Railway's
    /// is its bridge and the lift's door to it, all of them and nothing of
    /// the station house over it.
    func testTheConnection() throws {
        let part = try XCTUnwrap(Self.mrt.station?.connection), roof = try XCTUnwrap(part.roof)
        XCTAssertEqual(part.landmark, Self.tra.id)
        XCTAssertNil(Self.tra.station?.connection, "the two do not wait for each other")
        for (landmark, seam, ends, top) in [(Self.mrt, part.seam, Self.mrtSeam, roof.seam), (Self.tra, part.otherSeam, Self.traSeam, roof.other)] {
            let middle = (ends[0] + ends[1]) * 0.5
            XCTAssertLessThan(hypot(middle.x - seam.x, middle.y - seam.y), 0.01, landmark.id)
            for full in [true, false] {
                let model = landmark.model(full: full)
                for end in ends { _ = try Map3DDaqingStationsTests.corner(of: model, at: end, up: seam.z) }
                XCTAssertTrue(model.vertices.contains { $0.nz > 0.9 && abs($0.z - top) < 0.011 && hypot($0.x - middle.x, $0.y - middle.y) < 3 },
                              "\(landmark.id): no roof over the seam at \(top) m")
            }
        }
        for full in [true, false] {
            let within = Self.mrt.model(full: full).vertices.filter { part.holds(x: $0.x, y: $0.y) }
            let bridge = within.filter { $0.z > part.above && $0.z <= part.top }
            XCTAssertGreaterThan(bridge.count, 200)
            XCTAssertEqual(try XCTUnwrap(bridge.map(\.z).min()), 5.36, accuracy: 0.02, "the lift's door")
            XCTAssertEqual(try XCTUnwrap(bridge.map(\.z).max()), 9.63, accuracy: 0.02, "the lift's door")
            // Under the bridge only the station house's feet, over it only
            // the house, neither where the bridge has begun to move.
            for vertex in within where vertex.z <= part.above {
                XCTAssertLessThan(vertex.z, 1.61, "\(vertex.position)")
                XCTAssertEqual(part.eased(x: vertex.x, y: vertex.y), 0, "\(vertex.position)")
            }
            XCTAssertTrue(within.allSatisfy { $0.z <= part.top || $0.z > 10.9 })
        }
        for end in Self.mrtSeam { XCTAssertEqual(part.eased(x: end.x, y: end.y), 1) }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, no floor is under it,
    /// each stands on its own line's rails with nothing in the trains' way,
    /// and the bridge meets the landing.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let tra = Self.tra, mrt = Self.mrt
        let origin = try Self.originScene()
        var firstBuilder = origin.builder
        let first = try Self.measureBeginning(step: 0, tra: tra, mrt: mrt, builder: &firstBuilder,
                                              built: origin.built, snapshot: origin.snapshot, frame: origin.frame)
        let rest = try Self.parallel(15) { offset -> BeginningReport in
            let step = offset + 1
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            var (builder, built) = try Self.buildScene(round: mrt, world: world, heights: heights, railways: railways,
                                                       snapshot: snapshot, frame: frame)
            return try Self.measureBeginning(step: step, tra: tra, mrt: mrt, builder: &builder,
                                             built: built, snapshot: snapshot, frame: frame)
        }
        for report in [first] + rest {
            for item in report.landmarks {
                XCTAssertTrue(item.built, item.id)
                print("DECISION-2312 beginning \(report.step) \(item.id): feet \(item.least) m in the ground, the ground \(item.covered) m over a floor, \(item.share) cut away, rails \(item.rails)")
                XCTAssertGreaterThan(item.least, 0.3, "\(item.id) in the air")
                // Decision 2424: the lines are level through them; of Taiwan
                // Railway's, one long face of its deck, 25 cm under the
                // rails at one end, is all the trains' room reaches (0.20%).
                XCTAssertLessThan(item.share, 0.0025, "\(item.id) cut away for the trains")
            }
            assertSeam(report.seam)
        }
    }

    /// With each station bought by itself, with the Green Line, with that
    /// and TRA's station, whichever comes first, and with the demo's TRA (its
    /// main line is not on sale): each on its own rails and clear of the
    /// trains, nothing of the game's own stations in it, no street through
    /// it, of the map's buildings only their own gone, and the bridge level.
    ///
    /// The two lines cross 150 m north of the stations, so whichever is laid
    /// second goes over the first or under it: the Green Line over TRA's
    /// station, as the real one does; TRA's station bought after the Green
    /// Line on the ground, under its own model.
    func testTheyStandOverTheirLinesAndStations() async throws {
        struct Scenario: Sendable {
            let name: String
            let world: GameWorld
            let heights: HeightGrid?
            let railways: RealRailways?
            let tra: Bool
            let mrt: Bool
            let traOnTheGround: Bool
            let shared: Map3DSharedBuild
            let roads: [String: [[Map3DBaseMap.Point]]]
            let buildings: [String: [Map3DFootprints.Building]]
        }

        let base = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        let traOnly = base.copy()
        try Self.buySongzhu("tra_sched", on: traOnly)
        _ = traOnly.kept()
        let mrtOnly = base.copy()
        try Self.buySongzhu("tmrt", on: mrtOnly)
        _ = mrtOnly.kept()
        let greenOnly = base.copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: greenOnly)
        _ = greenOnly.kept()
        let traThenGreen = traOnly.copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: traThenGreen)
        _ = traThenGreen.kept()
        let greenThenTra = greenOnly.copy()
        try Self.buySongzhu("tra_sched", on: greenThenTra)
        _ = greenThenTra.kept()
        let demo = try await Map3DStudioStationPlacementTests.demo(at: "松竹", in: "tra_sched", laid: true).kept()

        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let tra = Self.tra, mrt = Self.mrt
        func decodedMap(for world: GameWorld) throws -> (roads: [String: [[Map3DBaseMap.Point]]], buildings: [String: [Map3DFootprints.Building]]) {
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), span = 500 * Double(WorldCoordinate.unitsPerMetre)
            var roads: [String: [[Map3DBaseMap.Point]]] = [:], buildings: [String: [Map3DFootprints.Building]] = [:]
            for landmark in [tra, mrt] {
                let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                let region = WorldRegion(minX: place.x - span, minY: place.y - span, maxX: place.x + span, maxY: place.y + span)
                roads[landmark.id] = Map3DBaseMap(tiles: baseTiles, frame: frame, region: region,
                                                  originX: place.x.rounded(), originY: place.y.rounded()).groundRoads.map(\.points)
                buildings[landmark.id] = Map3DFootprints(tiles: footTiles, frame: frame, region: region).buildings
            }
            return (roads, buildings)
        }
        // All 6 wholeTaiwan scenarios share the same anchor/frame/regions, so
        // PMTiles roads and footprints are decoded once for them and once for demo.
        let taiwanMap = try decodedMap(for: base.world)
        let demoMap = try decodedMap(for: demo.world)

        let scenarios: [Scenario] = [
            Scenario(name: "nothing", world: base.world, heights: base.heights, railways: base.railways,
                     tra: false, mrt: false, traOnTheGround: false, shared: Map3DSharedBuild(),
                     roads: taiwanMap.roads, buildings: taiwanMap.buildings),
            Scenario(name: "TRA's station alone", world: traOnly.world, heights: traOnly.heights, railways: traOnly.railways,
                     tra: true, mrt: false, traOnTheGround: false, shared: Map3DSharedBuild(),
                     roads: taiwanMap.roads, buildings: taiwanMap.buildings),
            Scenario(name: "the MRT's station alone", world: mrtOnly.world, heights: mrtOnly.heights, railways: mrtOnly.railways,
                     tra: false, mrt: true, traOnTheGround: false, shared: Map3DSharedBuild(),
                     roads: taiwanMap.roads, buildings: taiwanMap.buildings),
            Scenario(name: "the Green Line", world: greenOnly.world, heights: greenOnly.heights, railways: greenOnly.railways,
                     tra: false, mrt: true, traOnTheGround: false, shared: Map3DSharedBuild(),
                     roads: taiwanMap.roads, buildings: taiwanMap.buildings),
            Scenario(name: "TRA's station, then the Green Line", world: traThenGreen.world, heights: traThenGreen.heights, railways: traThenGreen.railways,
                     tra: true, mrt: true, traOnTheGround: false, shared: Map3DSharedBuild(),
                     roads: taiwanMap.roads, buildings: taiwanMap.buildings),
            Scenario(name: "the Green Line, then TRA's station", world: greenThenTra.world, heights: greenThenTra.heights, railways: greenThenTra.railways,
                     tra: true, mrt: true, traOnTheGround: true, shared: Map3DSharedBuild(),
                     roads: taiwanMap.roads, buildings: taiwanMap.buildings),
            Scenario(name: "the demo", world: demo.world, heights: demo.heights, railways: demo.railways,
                     tra: true, mrt: true, traOnTheGround: false, shared: Map3DSharedBuild(),
                     roads: demoMap.roads, buildings: demoMap.buildings),
        ]

        let tasks: [(scenario: Scenario, landmark: Map3DLandmarkRegistration, bought: Bool)] = scenarios.flatMap { scenario in
            [(scenario, tra, scenario.tra), (scenario, mrt, scenario.mrt)]
        }
        let reports = try Self.parallel(tasks.count) { index in
            let task = tasks[index]
            return try Self.inspectScenarioLandmark(
                scenarioName: task.scenario.name, world: task.scenario.world, heights: task.scenario.heights,
                railways: task.scenario.railways, shared: task.scenario.shared, landmark: task.landmark,
                tra: tra, mrt: mrt, bought: task.bought, traBought: task.scenario.tra,
                traOnTheGround: task.scenario.traOnTheGround,
                roads: task.scenario.roads[task.landmark.id] ?? [],
                buildings: task.scenario.buildings[task.landmark.id] ?? []
            )
        }
        for report in reports { assertScenarioLandmark(report) }
    }

    /// The bridge moves across with Taiwan Railway's station, however far
    /// that has been moved over its tracks, and only from the station house
    /// on: what is under the house stays, the seam goes all the way, and
    /// what is in between goes no further than its neighbours.
    func testTheBridgeReachesAStationMovedAcross() throws {
        var (builder, snapshot, frame) = try Self.scene()
        let metro = builder.stationLandmarkPlace(Self.mrt, snapshot: snapshot, frame: frame)
        let joined = try XCTUnwrap(metro.joined), part = joined.part
        var further = metro
        further.joined = (part, Map3DPoint(joined.at.x + 3, joined.at.y + 2, joined.at.z - 1), joined.roof.map { $0 + 2.5 })
        for full in [true, false] {
            let model = Self.mrt.model(full: full), one = metro.stood(model), two = further.stood(model)
            var whole = 0, kept = 0
            for (vertex, (a, b)) in zip(model.vertices, zip(one.vertices, two.vertices)) {
                let share = part.eased(x: vertex.x, y: vertex.y)
                guard part.holds(x: vertex.x, y: vertex.y), vertex.z > part.above, vertex.z <= part.top else {
                    XCTAssertEqual(a.position, b.position, "not the bridge's")
                    continue
                }
                XCTAssertEqual(b.x - a.x, 3 * share, accuracy: 0.001)
                XCTAssertEqual(b.z - a.z, -share, accuracy: 0.001)
                XCTAssertEqual(b.y - a.y, 2 + 0.5 * (vertex.z - part.seam.z) / (9.38 - part.seam.z), accuracy: 0.001)
                if share == 1 { whole += 1 } else if share == 0 { kept += 1 }
            }
            XCTAssertGreaterThan(whole, 20)
            XCTAssertGreaterThan(kept, 20)
        }
    }

    /// With Taiwan Railway's station not standing (its model in the way of
    /// the trains there), the metro's stands all the same, its bridge at its
    /// own floors.
    func testTheMetroStandsWithoutTheOther() throws {
        var (builder, snapshot, frame) = try Self.scene()
        let joined = builder.stationLandmarkPlace(Self.mrt, snapshot: snapshot, frame: frame)
        XCTAssertNotNil(joined.joined)
        let other = builder.stationLandmarkPlace(Self.tra, snapshot: snapshot, frame: frame)
        builder.state.landmarks.stationPlaces[Self.mrt.id] = nil
        builder.state.landmarks.stationPlaces[Self.tra.id] = Map3DScene.Builder.StationLandmarkPlace(
            centre: other.centre, ground: other.ground, plinths: [], rails: other.rails, keeps: other.keeps, room: other.room,
            intrusion: other.intrusion, share: 1, plan: other.plan)
        let alone = builder.stationLandmarkPlace(Self.mrt, snapshot: snapshot, frame: frame)
        XCTAssertNil(alone.joined)
        XCTAssertTrue(alone.stands)
        XCTAssertEqual(alone.centre, joined.centre)
        for full in [true, false] {
            let model = Self.mrt.model(full: full)
            for (vertex, stood) in zip(model.vertices, alone.stood(model).vertices) {
                XCTAssertEqual(stood.y, alone.height(of: vertex.z), accuracy: 0.001)
                XCTAssertEqual(stood.x, alone.centre.x + vertex.x, accuracy: 0.001)
            }
        }
    }

    // MARK: -

    private struct BeginningLandmarkReport: Sendable {
        let id: String
        let built: Bool
        let least: Float
        let covered: Float
        let share: Float
        let rails: Float
    }

    private struct SeamPairReport: Sendable {
        let what: String
        let cornerPairs: [(pY: Float, qY: Float, gap: Float)]
        let roofMrt: Float
        let roofTra: Float
        let overlap: Float
    }

    private struct SeamReport: Sendable {
        let log: String
        let pairs: [SeamPairReport]
    }

    private struct BeginningReport: Sendable {
        let step: Int
        let landmarks: [BeginningLandmarkReport]
        let seam: SeamReport
    }

    private struct ScenarioLandmarkReport: Sendable {
        let scenarioName: String
        let landmarkID: String
        let what: String
        let built: Bool
        let railsDrawn: Float?
        let share: Float
        let shareLimit: Float
        let low: Bool
        let stands: Bool
        let intrusions: [Float]
        let bought: Bool
        let gameStationNames: [String]
        let gameChecks: [(underLandmark: Bool, laidPlatforms: Bool)]
        let houseInPlan: Bool
        let exitInPlan: Bool
        let streetUnder: Int
        let streetLeast: Float
        let buildingsGone: [SIMD2<Float>]
        let buildingsDrawn: Int
        let buildingConflict: SIMD2<Float>?
        let seam: SeamReport
    }

    private func assertSeam(_ report: SeamReport) {
        for pair in report.pairs {
            for c in pair.cornerPairs {
                XCTAssertEqual(c.pY, c.qY, accuracy: 0.001, "\(pair.what): a step at the seam")
                XCTAssertEqual(c.gap, 0.006, accuracy: 0.003, "\(pair.what): the seam")
            }
            XCTAssertEqual(pair.roofMrt, pair.roofTra, accuracy: 0.02, "\(pair.what): a step in the roof")
            XCTAssertLessThan(pair.overlap, 0.001, "\(pair.what): one station in the other")
        }
        print(report.log)
    }

    private func assertScenarioLandmark(_ report: ScenarioLandmarkReport) {
        let what = report.what
        print("DECISION-2312 \(what): rails \(report.railsDrawn ?? -1) share \(report.share) stands \(report.stands)")
        XCTAssertTrue(report.built, what)
        XCTAssertLessThan(report.share, report.shareLimit, "\(what): cut away for the trains")
        XCTAssertEqual(report.railsDrawn == nil, report.low, what)
        for intrusion in report.intrusions {
            XCTAssertEqual(intrusion, 0, accuracy: 0.05, "\(what): in the trains' room")
        }
        XCTAssertEqual(report.gameStationNames.count, report.bought ? 1 : 0, "\(what): \(report.gameStationNames)")
        for check in report.gameChecks {
            XCTAssertTrue(check.underLandmark, what)
            XCTAssertEqual(check.laidPlatforms, report.low, "\(what): the game's platforms")
        }
        XCTAssertFalse(report.houseInPlan, "\(what): a station house in it")
        XCTAssertFalse(report.exitInPlan, "\(what): an entrance in it")
        print("\(report.scenarioName): \(report.landmarkID): streets under it: \(report.streetUnder) places, \(report.streetLeast) m")
        XCTAssertGreaterThan(report.streetLeast, 4.5, "\(report.scenarioName): \(report.landmarkID): a street through it")
        if let conflict = report.buildingConflict {
            XCTFail("\(report.scenarioName): the building round \(conflict) stands in \(report.landmarkID)")
        }
        print("\(report.scenarioName): \(report.landmarkID): buildings gone \(report.buildingsGone), drawn \(report.buildingsDrawn)")
        XCTAssertGreaterThan(report.buildingsDrawn, 20, report.landmarkID)
        assertSeam(report.seam)
    }

    nonisolated private static func measureBeginning(
        step: Int, tra: Map3DLandmarkRegistration, mrt: Map3DLandmarkRegistration,
        builder: inout Map3DScene.Builder, built: Set<String>, snapshot: RailwaySnapshot, frame: RealWorldFrame
    ) throws -> BeginningReport {
        var items: [BeginningLandmarkReport] = []
        for landmark in [tra, mrt] {
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            let rails = try XCTUnwrap(place.rails, landmark.id).drawn
            let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
            let floors = landmark.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > landmark.sink - 0.02 && $0.z < landmark.sink + 2 }
            func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
            let least = feet.map(ground).min()!, covered = floors.map { ground($0) - $0.z }.max()!
            items.append(BeginningLandmarkReport(id: landmark.id, built: built.contains(landmark.id),
                                                 least: least, covered: covered, share: place.share, rails: rails))
        }
        let seam = try Self.inspectSeam(tra: tra, mrt: mrt, &builder, snapshot, frame, "beginning \(step)")
        return BeginningReport(step: step, landmarks: items, seam: seam)
    }

    nonisolated private static func inspectScenarioLandmark(
        scenarioName name: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        shared: Map3DSharedBuild, landmark: Map3DLandmarkRegistration,
        tra: Map3DLandmarkRegistration, mrt: Map3DLandmarkRegistration,
        bought: Bool, traBought: Bool, traOnTheGround: Bool,
        roads: [[Map3DBaseMap.Point]], buildings: [Map3DFootprints.Building]
    ) throws -> ScenarioLandmarkReport {
        let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let what = "\(name): \(landmark.id)"
        var (builder, built) = try Self.buildScene(round: landmark, world: world, heights: heights, railways: railways,
                                                   snapshot: snapshot, frame: frame, shared: shared)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let low = traOnTheGround && landmark.id == tra.id
        let aside = bought && landmark.id == mrt.id && !traBought && world.acquisition(of: "tmrt:TG") == nil
        let face = !traBought && landmark.id == tra.id
        let shareLimit: Float = low ? 0.12 : aside ? 0.05 : face ? 0.0025 : 0.001
        let intrusions = [true, false].map { place.room.intrusion(of: place.mesh(landmark.model(full: $0))) }
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        let gameChecks = games.map { station in
            (builder.state.stations.underStationLandmarks.contains(station.id),
             builder.state.platforms.laidPlatforms.contains { $0.station == station.id })
        }
        let houseInPlan = builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }
        let exitInPlan = builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }
        let (streetUnder, streetLeast) = Self.inspectStreets(landmark, &builder, place, roads: roads, reach: (60, 120))
        let (gone, drawn, conflict) = Self.inspectBuildings(landmark, &builder, place, frame, buildings: buildings)
        let seam = try Self.inspectSeam(tra: tra, mrt: mrt, &builder, snapshot, frame, what)
        return ScenarioLandmarkReport(
            scenarioName: name, landmarkID: landmark.id, what: what, built: built.contains(landmark.id),
            railsDrawn: place.rails?.drawn, share: place.share, shareLimit: shareLimit, low: low, stands: place.stands,
            intrusions: intrusions, bought: bought, gameStationNames: games.map(\.name), gameChecks: gameChecks,
            houseInPlan: houseInPlan, exitInPlan: exitInPlan, streetUnder: streetUnder, streetLeast: streetLeast,
            buildingsGone: gone, buildingsDrawn: drawn, buildingConflict: conflict, seam: seam
        )
    }

    /// The two floors at one height along the seam and the two roofs over
    /// it, 6 mm between them, and nothing of one station over or under the
    /// other.
    nonisolated private static func inspectSeam(
        tra: Map3DLandmarkRegistration, mrt: Map3DLandmarkRegistration,
        _ builder: inout Map3DScene.Builder, _ snapshot: RailwaySnapshot, _ frame: RealWorldFrame, _ name: String
    ) throws -> SeamReport {
        let part = try XCTUnwrap(mrt.station?.connection), top = try XCTUnwrap(part.roof)
        let metro = builder.stationLandmarkPlace(mrt, snapshot: snapshot, frame: frame)
        let railway = builder.stationLandmarkPlace(tra, snapshot: snapshot, frame: frame)
        func roof(_ model: LandmarkMesh, _ stood: Map3DMesh, _ up: Float, _ holds: (Map3DVertex) -> Bool) throws -> Float {
            stood.vertices[try XCTUnwrap(model.vertices.firstIndex { $0.nz > 0.9 && abs($0.z - up) < 0.011 && holds($0) })].y
        }
        let traSides = [true, false].map { other -> (other: Bool, model: LandmarkMesh, mesh: Map3DMesh) in
            let landing = tra.model(full: other)
            return (other, landing, railway.stood(landing))
        }
        var pairs: [SeamPairReport] = [], log = ""
        for full in [true, false] {
            let near = mrt.model(full: full), mesh = metro.stood(near)
            let mrtRoof = try roof(near, mesh, top.seam) { part.holds(x: $0.x, y: $0.y) }
            let mrtCorners = try Self.mrtSeam.map { mesh.vertices[try Self.corner(of: near, at: $0, up: part.seam.z)].position }
            for side in traSides {
                let what = "\(name): \(full) \(side.other)"
                let traCorners = try Self.traSeam.map { side.mesh.vertices[try Self.corner(of: side.model, at: $0, up: part.otherSeam.z)].position }
                let cornerPairs = zip(mrtCorners, traCorners).map { p, q in (pY: p.y, qY: q.y, gap: hypot(p.x - q.x, p.z - q.z)) }
                let traRoof = try roof(side.model, side.mesh, top.other) { abs($0.x - part.otherSeam.x) < 6 && abs($0.y - part.otherSeam.y) < 3 }
                pairs.append(SeamPairReport(what: what, cornerPairs: cornerPairs, roofMrt: mrtRoof, roofTra: traRoof,
                                            overlap: Self.overlap(mesh, side.mesh)))
            }
            if full {
                let joined = try XCTUnwrap(metro.joined), roofY = try XCTUnwrap(joined.roof)
                log = "DECISION-2312 \(name): the seam \(joined.at.y - metro.ground - mrt.sink) m over the metro's street, "
                    + "\(joined.at.y - metro.height(of: part.seam.z)) m over its own floor, the roof \(roofY - joined.at.y) m over that, "
                    + "\(metro.height(of: 10.96) - roofY) m under the station house"
            }
        }
        return SeamReport(log: log, pairs: pairs)
    }

    /// Mathematically identical to ``Map3DDaqingStationsTests/checkStreets``,
    /// reusing decoded roads and pre-indexed non-degenerate mesh triangles.
    nonisolated private static func inspectStreets(
        _ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder,
        _ place: Map3DScene.Builder.StationLandmarkPlace, roads: [[Map3DBaseMap.Point]],
        reach: (east: Float, north: Float)
    ) -> (under: Int, least: Float) {
        let stood = [true, false].map { Self.IndexedMesh(place.stood(landmark.model(full: $0))) }
        var under = 0, least = Float.infinity
        for road in roads {
            for (a, b) in zip(road, road.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                    guard abs(at.x - place.centre.x) < reach.east, abs(at.z - place.centre.z) < reach.north else { continue }
                    var lowest: Float?
                    for indexed in stood {
                        if let y = indexed.lowest(over: at) { lowest = min(lowest ?? .infinity, y) }
                    }
                    guard let lowest else { continue }
                    under += 1
                    least = min(least, lowest - builder.drawnGround(x: at.x, z: at.z))
                }
            }
        }
        return (under, least)
    }

    /// Mathematically identical to ``Map3DDaqingStationsTests/checkBuildings``,
    /// reusing decoded footprints and AABB pre-filtering the polygon test.
    nonisolated private static func inspectBuildings(
        _ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder,
        _ place: Map3DScene.Builder.StationLandmarkPlace, _ frame: RealWorldFrame,
        buildings: [Map3DFootprints.Building]
    ) -> (gone: [SIMD2<Float>], drawn: Int, conflict: SIMD2<Float>?) {
        let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let origin = builder.point(x: spot.x, y: spot.y, height: 0)
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - origin.x, origin.z - p.z) }
        let points = Array(Set([true, false].flatMap { place.stood(landmark.model(full: $0)).vertices }.map { local($0.position) }))
        builder.target = .near
        func triangles(_ b: Map3DScene.Builder) -> Int { b.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [SIMD2<Float>] = [], drawn = 0, conflict: SIMD2<Float>?
        for building in buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { local(builder.point(x: $0.x, y: $0.y, height: 0)) }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 200, abs(middle.y) < 200 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if triangles(alone) == placed {
                gone.append(middle)
            } else {
                drawn += 1
                var low = ring[0], high = ring[0]
                for p in ring.dropFirst() { low = pointwiseMin(low, p); high = pointwiseMax(high, p) }
                if conflict == nil, points.contains(where: { $0.x >= low.x && $0.x <= high.x && $0.y >= low.y && $0.y <= high.y && Self.inside($0, ring) }) {
                    conflict = middle
                }
            }
        }
        return (gone, drawn, conflict)
    }

    private struct IndexedMesh {
        struct Tri {
            let minX, maxX, minZ, maxZ: Float
            let ax, ay, az, bx, by, bz, cx, cy, cz, invArea: Float
        }
        let minX, maxX, minZ, maxZ: Float
        let tris: [Tri]

        init(_ mesh: Map3DMesh) {
            var loX = Float.infinity, hiX = -Float.infinity, loZ = Float.infinity, hiZ = -Float.infinity
            var list: [Tri] = []
            if mesh.indices.count >= 3 {
                list.reserveCapacity(mesh.indices.count / 3)
                for i in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[i])], b = mesh.vertices[Int(mesh.indices[i + 1])], c = mesh.vertices[Int(mesh.indices[i + 2])]
                    let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
                    guard abs(area) > 1e-4 else { continue }
                    let tMinX = min(a.x, min(b.x, c.x)), tMaxX = max(a.x, max(b.x, c.x))
                    let tMinZ = min(a.z, min(b.z, c.z)), tMaxZ = max(a.z, max(b.z, c.z))
                    loX = min(loX, tMinX); hiX = max(hiX, tMaxX); loZ = min(loZ, tMinZ); hiZ = max(hiZ, tMaxZ)
                    list.append(Tri(minX: tMinX, maxX: tMaxX, minZ: tMinZ, maxZ: tMaxZ,
                                    ax: a.x, ay: a.y, az: a.z, bx: b.x, by: b.y, bz: b.z, cx: c.x, cy: c.y, cz: c.z, invArea: 1 / area))
                }
            }
            (minX, maxX, minZ, maxZ, tris) = (loX, hiX, loZ, hiZ, list)
        }

        func lowest(over at: Map3DPoint) -> Float? {
            guard at.x >= minX, at.x <= maxX, at.z >= minZ, at.z <= maxZ else { return nil }
            var found: Float?
            for t in tris where at.x >= t.minX && at.x <= t.maxX && at.z >= t.minZ && at.z <= t.maxZ {
                let v = ((at.x - t.ax) * (t.cz - t.az) - (at.z - t.az) * (t.cx - t.ax)) * t.invArea
                let w = ((t.bx - t.ax) * (at.z - t.az) - (t.bz - t.az) * (at.x - t.ax)) * t.invArea
                guard v >= 0, w >= 0, v + w <= 1 else { continue }
                found = min(found ?? .infinity, t.ay + (t.by - t.ay) * v + (t.cy - t.ay) * w)
            }
            return found
        }
    }

    nonisolated private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }

    nonisolated private static func corner(of model: LandmarkMesh, at spot: SIMD2<Float>, up: Float) throws -> Int {
        try XCTUnwrap(model.vertices.firstIndex { abs($0.x - spot.x) < 0.011 && abs($0.y - spot.y) < 0.011 && abs($0.z - up) < 0.011 }, "\(spot) \(up)")
    }

    nonisolated private static func overlap(_ a: Map3DMesh, _ b: Map3DMesh) -> Float {
        typealias Flat = (corners: [SIMD2<Float>], low: SIMD2<Float>, high: SIMD2<Float>)
        func box(_ points: [SIMD2<Float>]) -> (low: SIMD2<Float>, high: SIMD2<Float>) {
            points.reduce((points[0], points[0])) { (pointwiseMin($0.0, $1), pointwiseMax($0.1, $1)) }
        }
        func meets(_ a: (low: SIMD2<Float>, high: SIMD2<Float>), _ b: (low: SIMD2<Float>, high: SIMD2<Float>)) -> Bool {
            a.low.x < b.high.x && b.low.x < a.high.x && a.low.y < b.high.y && b.low.y < a.high.y
        }
        func area(_ polygon: [SIMD2<Float>]) -> Float {
            guard polygon.count > 2 else { return 0 }
            return (1..<(polygon.count - 1)).reduce(0) { sum, i in
                let p = polygon[i] - polygon[0], q = polygon[i + 1] - polygon[0]
                return sum + (p.x * q.y - p.y * q.x) / 2
            }
        }
        let boxes = [a, b].map { mesh in box(mesh.vertices.map { SIMD2($0.x, $0.z) }) }
        func flat(_ mesh: Map3DMesh, in other: (low: SIMD2<Float>, high: SIMD2<Float>)) -> [Flat] {
            stride(from: 0, to: mesh.indices.count - 2, by: 3).compactMap { at in
                var corners = (0..<3).map { i in let v = mesh.vertices[Int(mesh.indices[at + i])]; return SIMD2(v.x, v.z) }
                let bounds = box(corners)
                guard meets(bounds, other), abs(area(corners)) > 1e-5 else { return nil }
                if area(corners) < 0 { corners.reverse() }
                return (corners, bounds.low, bounds.high)
            }
        }
        let second = flat(b, in: boxes[0])
        var most: Float = 0
        for one in flat(a, in: boxes[1]) {
            for two in second where meets((one.low, one.high), (two.low, two.high)) {
                var polygon = one.corners
                for (p, q) in zip(two.corners, two.corners.dropFirst() + two.corners.prefix(1)) where !polygon.isEmpty {
                    func side(_ r: SIMD2<Float>) -> Float { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
                    var cut: [SIMD2<Float>] = []
                    for (r, s) in zip(polygon, polygon.dropFirst() + polygon.prefix(1)) {
                        let m = side(r), n = side(s)
                        if m >= 0 { cut.append(r) }
                        if (m >= 0) != (n >= 0) { cut.append(r + (s - r) * (m / (m - n))) }
                    }
                    polygon = cut
                }
                most = max(most, area(polygon))
            }
        }
        return most
    }

    // MARK: -

    /// The ends of the seam on each model, from the studio's measurements.
    nonisolated private static let mrtSeam: [SIMD2<Float>] = [.init(49.74, -55.38), .init(50.48, -51.41)]
    nonisolated private static let traSeam: [SIMD2<Float>] = [.init(-10.71, 50.17), .init(-9.97, 54.14)]

    /// Buys `system`'s Songzhu by itself, as its pin's card does.
    private static func buySongzhu(_ system: String, on session: GameSession) throws {
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station("松竹", in: system)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
    }

    /// The two stations with nothing bought.
    private static func scene() throws -> (Map3DScene.Builder, RailwaySnapshot, RealWorldFrame) {
        let origin = try originScene()
        return (origin.builder, origin.snapshot, origin.frame)
    }

    nonisolated private static func buildScene(
        round landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        snapshot: RailwaySnapshot, frame: RealWorldFrame, shared: Map3DSharedBuild? = nil, reach: Double = 500
    ) throws -> (builder: Map3DScene.Builder, built: Set<String>) {
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let span = reach * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: place.x - span, minY: place.y - span, maxX: place.x + span, maxY: place.y + span)
        var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world, heights: heights)
        if let shared { builder.shared = shared }
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        let realTrains = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return (builder, built)
    }

    private final class WorkerPool<T: Sendable>: @unchecked Sendable {
        let lock = NSLock()
        var next = 0
        var results: [Result<T, Error>?]
        init(_ count: Int) { results = Array(repeating: nil, count: count) }
        func take(_ count: Int) -> Int? { lock.withLock { guard next < count else { return nil }; defer { next += 1 }; return next } }
        func store(_ index: Int, _ result: Result<T, Error>) { lock.withLock { results[index] = result } }
    }

    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        guard count > 1 else { return try (0..<count).map(work) }
        let workers = min(count, max(1, min(ProcessInfo.processInfo.activeProcessorCount, 4)))
        let pool = WorkerPool<T>(count), group = DispatchGroup()
        for _ in 0..<workers {
            group.enter()
            let thread = Thread {
                while let index = pool.take(count) { pool.store(index, Result { try work(index) }) }
                group.leave()
            }
            thread.stackSize = 16 << 20
            thread.start()
        }
        group.wait()
        return try pool.results.map { try $0!.get() }
    }

    /// A new game begun `east` and `north` metres from TRA's.
    nonisolated private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let origin = Map3DSongzhuTRAStation.registration
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: origin.latitude + north / degree,
                                             longitudeDegrees: origin.longitude + east / (degree * cos(origin.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }
}
