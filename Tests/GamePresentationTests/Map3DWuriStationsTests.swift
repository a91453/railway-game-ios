import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2295: Taiwan Railway's Wuri on the ground and the Taichung
/// MRT's over it 250 m to the east, the studio's two models: as they were
/// passed; their feet in the ground and their floors out of it wherever the
/// game began; of the real buildings only their own not drawn again; each on
/// its own line's rails, whichever of the two is bought, with none of the
/// game's own buildings and platforms in either, and out of the streets.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DWuriStationsTests: XCTestCase {
    private static let tra = Map3DWuriTRAStation.registration
    private static let mrt = Map3DWuriMRTStation.registration

    // MARK: - Read-only shared origin scenes and map tiles (decision 2472)

    /// Read-only bundle transferred from worker thread to `@MainActor` cache
    /// once built; callers always mutate a local value copy of `builder`.
    private struct OriginScene: @unchecked Sendable {
        let world: GameWorld
        let frame: RealWorldFrame
        let snapshot: RailwaySnapshot
        let builder: Map3DScene.Builder
        let built: Set<String>
    }

    private static var sharedOrigins: [String: OriginScene] = [:]
    private static var sharedBaseMap: BaseMapTiles?
    private static var sharedFootprints: FootprintTiles?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedOrigins = [:]
            sharedBaseMap = nil
            sharedFootprints = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func originScenes() throws -> (tra: OriginScene, mrt: OriginScene) {
        if let traOrigin = sharedOrigins[tra.id], let mrtOrigin = sharedOrigins[mrt.id] {
            return (traOrigin, mrtOrigin)
        }
        let world = try world(east: 0, north: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), railways = try BundledRealData.railways()
        let shared = warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
        let landmarks = [tra, mrt]
        let built = try parallel(landmarks.count) { index -> OriginScene in
            let (builder, ids) = try Self.buildScene(round: landmarks[index], world: world, heights: heights,
                                                     railways: railways, snapshot: snapshot, frame: frame, shared: shared)
            return OriginScene(world: world, frame: frame, snapshot: snapshot, builder: builder, built: ids)
        }
        sharedOrigins[tra.id] = built[0]
        sharedOrigins[mrt.id] = built[1]
        return (built[0], built[1])
    }

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let sharedBaseMap { return sharedBaseMap }
        let loaded = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        sharedBaseMap = loaded
        return loaded
    }

    private static func footprintTiles() throws -> FootprintTiles {
        if let sharedFootprints { return sharedFootprints }
        let loaded = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        sharedFootprints = loaded
        return loaded
    }

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright panes are
    /// glass.
    func testTheModelsAreTheStudios() throws {
        for (landmark, counts, box, panes) in [
            (Self.tra, (5_484, 1_980), [-152.24, 116.90, -26.16, 25.91, 0, 8.44], [Map3DPalette.paneSky]),
            (Self.mrt, (5_980, 2_480), [-46.04, 42.48, -92.81, 46.62, 0, 32.49], [Map3DPalette.bridge, Map3DPalette.paneSky, Map3DPalette.patinaGreen]),
        ] as [(Map3DLandmarkRegistration, (Int, Int), [Float], [UInt32])] {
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
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && panes.contains($0.color) && abs($0.nz) < 0.5 }, name)
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, no floor is under it,
    /// each stands on its own line's rails and little of it is in the trains'
    /// way.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let landmarks = [Self.tra, Self.mrt]
        let feetByLandmark = landmarks.map { landmark in [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } } }
        let floorsByLandmark = landmarks.map { landmark in
            landmark.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > landmark.sink - 0.02 && $0.z < landmark.sink + 2 }
        }
        let origins = try Self.originScenes()
        let originPair = [origins.tra, origins.mrt]
        let step0: [LandmarkStep] = try (0..<2).map { i in
            var builder = originPair[i].builder
            return try Self.measureBeginning(landmarks[i], builder: &builder, built: originPair[i].built,
                                             snapshot: originPair[i].snapshot, frame: originPair[i].frame,
                                             feet: feetByLandmark[i], floors: floorsByLandmark[i])
        }
        let rest = try Self.parallel(15) { offset -> [LandmarkStep] in
            let step = offset + 1
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
            return try (0..<2).map { i in
                var (builder, built) = try Self.buildScene(round: landmarks[i], world: world, heights: heights,
                                                           railways: railways, snapshot: snapshot, frame: frame, shared: shared)
                return try Self.measureBeginning(landmarks[i], builder: &builder, built: built,
                                                 snapshot: snapshot, frame: frame,
                                                 feet: feetByLandmark[i], floors: floorsByLandmark[i])
            }
        }
        let allSteps = [step0] + rest
        for (i, landmark) in landmarks.enumerated() {
            var least = Float.infinity, covered = -Float.infinity, cut: Float = 0, rails: [Float] = [], moved: Float = 0
            for stepPair in allSteps {
                let item = stepPair[i]
                XCTAssertTrue(item.built, landmark.id)
                rails.append(item.rails)
                cut = max(cut, item.cut)
                moved = max(moved, item.moved)
                least = min(least, item.least)
                covered = max(covered, item.covered)
            }
            print("DECISION-2295 \(landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, \(cut) cut away, rails \(rails.min()!)–\(rails.max()!), moved \(moved)")
            XCTAssertGreaterThan(least, 0.3, "\(landmark.id) in the air")
            // Measured: 0.16 m over the ledge behind Exit 2's tower at 4 of
            // the 16, no door's; over nothing of TRA's.
            XCTAssertLessThan(covered, 0.2, "the ground over \(landmark.id)'s floors")
            XCTAssertEqual(cut, 0, "\(landmark.id) cut away for the trains")
        }
    }

    /// Of the map's buildings only their own are not drawn again, and none of
    /// the others is under anything of them; and the streets have no part of
    /// either lower than 4.5 m over them.
    func testOnTheMap() throws {
        struct MapReport: Sendable {
            let landmarkID: String
            let streetUnder: Int
            let streetLeast: Float
            let gone: [SIMD2<Float>]
            let drawn: Int
            let conflict: SIMD2<Float>?
        }

        let origins = try Self.originScenes()
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let items: [(Map3DLandmarkRegistration, OriginScene)] = [(Self.tra, origins.tra), (Self.mrt, origins.mrt)]
        let reports = try Self.parallel(items.count) { index -> MapReport in
            let (landmark, origin) = items[index]
            var builder = origin.builder
            builder.shared = Map3DSharedBuild()
            let place = builder.stationLandmarkPlace(landmark, snapshot: origin.snapshot, frame: origin.frame)
            let roads = Map3DBaseMap(tiles: baseTiles, frame: origin.frame, region: builder.region,
                                     originX: builder.originX, originY: builder.originY).groundRoads.map(\.points)
            let buildings = Map3DFootprints(tiles: footTiles, frame: origin.frame, region: builder.region).buildings
            let (under, least) = Self.inspectStreets(landmark, &builder, place, roads: roads, reach: (180, 115))
            let (gone, drawn, conflict) = Self.inspectBuildings(landmark, &builder, place, origin.frame, buildings: buildings, limit: 250)
            return MapReport(landmarkID: landmark.id, streetUnder: under, streetLeast: least,
                             gone: gone, drawn: drawn, conflict: conflict)
        }
        // TRA's house and platform; the MRT's hall, its tower and Exit 1's
        // hall with the bridge to it; from each one's own origin.
        let own: [String: [SIMD2<Float>]] = [
            Self.tra.id: [.init(5.9, 4.3), .init(7.4, -19.3), .init(248.3, -0.6)],
            Self.mrt.id: [.init(-5.2, -2.0), .init(29.3, 27.6), .init(14.0, -52.9), .init(-247.6, 2.9), .init(-246.1, -20.7)],
        ]
        for report in reports {
            print("DECISION-2295 nothing: \(report.landmarkID): streets under it: \(report.streetUnder) places, \(report.streetLeast) m")
            XCTAssertGreaterThan(report.streetLeast, 4.5, "nothing: \(report.landmarkID): a street through it")
            if let conflict = report.conflict {
                XCTFail("nothing: the building round \(conflict) stands in \(report.landmarkID)")
            }
            print("DECISION-2295 nothing: \(report.landmarkID): buildings gone \(report.gone), drawn \(report.drawn)")
            let wanted = own[report.landmarkID] ?? []
            XCTAssertEqual(report.gone.count, wanted.count, "\(report.landmarkID): \(report.gone)")
            for middle in wanted {
                XCTAssertTrue(report.gone.contains { hypot($0.x - middle.x, $0.y - middle.y) < 1 }, "\(report.landmarkID): \(middle)")
            }
            XCTAssertGreaterThan(report.drawn, 20, report.landmarkID)
        }
    }

    /// With each station bought by itself, with the Green Line, with that
    /// and TRA's station, and with the demo's TRA (its main line is not on
    /// sale): each on its own rails and clear of the trains, nothing of the
    /// game's own stations in it.
    func testTheyStandOverTheirLinesAndStations() async throws {
        struct Scenario: Sendable {
            let name: String
            let world: GameWorld
            let snapshot: RailwaySnapshot
            let frame: RealWorldFrame
            let heights: HeightGrid?
            let railways: RealRailways?
            let tra: Bool
            let mrt: Bool
            let shared: Map3DSharedBuild
            let roads: [String: [[Map3DBaseMap.Point]]]
            let buildings: [String: [Map3DFootprints.Building]]
        }

        let base = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        let traOnly = base.copy()
        try Self.buyWuri("tra_sched", on: traOnly)
        _ = traOnly.kept()
        let mrtOnly = base.copy()
        try Self.buyWuri("tmrt", on: mrtOnly)
        _ = mrtOnly.kept()
        let greenOnly = base.copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: greenOnly)
        _ = greenOnly.kept()
        let greenAndTra = greenOnly.copy()
        try Self.buyWuri("tra_sched", on: greenAndTra)
        _ = greenAndTra.kept()
        let demo = try await Map3DStudioStationPlacementTests.demo(at: "烏日", in: "tra_sched", laid: true).kept()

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
        // All 4 wholeTaiwan scenarios share the same anchor/frame/regions.
        let taiwanMap = try decodedMap(for: base.world)
        let demoMap = try decodedMap(for: demo.world)

        func makeScenario(_ name: String, _ session: GameSession, tra: Bool, mrt: Bool,
                          map: (roads: [String: [[Map3DBaseMap.Point]]], buildings: [String: [Map3DFootprints.Building]])) throws -> Scenario {
            let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
            let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: session.railways)
            return Scenario(name: name, world: world, snapshot: snapshot, frame: frame, heights: session.heights,
                            railways: session.railways, tra: tra, mrt: mrt, shared: shared,
                            roads: map.roads, buildings: map.buildings)
        }
        let scenarios: [Scenario] = [
            try makeScenario("TRA's station alone", traOnly, tra: true, mrt: false, map: taiwanMap),
            try makeScenario("the MRT's station alone", mrtOnly, tra: false, mrt: true, map: taiwanMap),
            try makeScenario("the Green Line", greenOnly, tra: false, mrt: true, map: taiwanMap),
            try makeScenario("the Green Line and TRA's station", greenAndTra, tra: true, mrt: true, map: taiwanMap),
            try makeScenario("the demo", demo, tra: true, mrt: true, map: demoMap),
        ]

        let tasks: [(scenario: Scenario, landmark: Map3DLandmarkRegistration, bought: Bool)] = scenarios.flatMap { s in
            [(s, tra, s.tra), (s, mrt, s.mrt)]
        }
        let reports = try Self.parallel(tasks.count) { index in
            let task = tasks[index]
            return try Self.inspectScenarioLandmark(
                scenarioName: task.scenario.name, world: task.scenario.world, snapshot: task.scenario.snapshot,
                frame: task.scenario.frame, heights: task.scenario.heights, railways: task.scenario.railways,
                shared: task.scenario.shared, landmark: task.landmark, traID: tra.id, bought: task.bought,
                roads: task.scenario.roads[task.landmark.id] ?? [],
                buildings: task.scenario.buildings[task.landmark.id] ?? []
            )
        }
        for report in reports { assertScenarioReport(report) }
    }

    // MARK: -

    private struct ScenarioReport: Sendable {
        let scenarioName: String
        let landmarkID: String
        let isTRA: Bool
        let what: String
        let built: Bool
        let railsDrawn: Float?
        let share: Float
        let moved: Float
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
    }

    private func assertScenarioReport(_ r: ScenarioReport) {
        let what = r.what
        print("DECISION-2295 \(what): rails \(r.railsDrawn ?? -1) share \(r.share) moved \(r.moved) stands \(r.stands)")
        XCTAssertTrue(r.built, what)
        XCTAssertLessThan(r.share, 0.01, "\(what): cut away for the trains")
        let rails = r.railsDrawn
        XCTAssertNotNil(rails, what)
        if let rails {
            if r.isTRA { XCTAssertLessThan(rails, 4, "\(what): on the MRT's rails") }
            else { XCTAssertGreaterThan(rails, 8, "\(what): on TRA's rails") }
        }
        for intrusion in r.intrusions {
            XCTAssertEqual(intrusion, 0, accuracy: 0.05, "\(what): in the trains' room")
        }
        XCTAssertEqual(r.gameStationNames.count, r.bought ? 1 : 0, "\(what): \(r.gameStationNames)")
        for check in r.gameChecks {
            XCTAssertTrue(check.underLandmark, what)
            XCTAssertFalse(check.laidPlatforms, "\(what): the game's platforms")
        }
        XCTAssertFalse(r.houseInPlan, "\(what): a station house in it")
        XCTAssertFalse(r.exitInPlan, "\(what): an entrance in it")
        print("DECISION-2295 \(r.scenarioName): \(r.landmarkID): streets under it: \(r.streetUnder) places, \(r.streetLeast) m")
        XCTAssertGreaterThan(r.streetLeast, 4.5, "\(r.scenarioName): \(r.landmarkID): a street through it")
        if let conflict = r.buildingConflict {
            XCTFail("\(r.scenarioName): the building round \(conflict) stands in \(r.landmarkID)")
        }
        print("DECISION-2295 \(r.scenarioName): \(r.landmarkID): buildings gone \(r.buildingsGone), drawn \(r.buildingsDrawn)")
    }

    private struct LandmarkStep: Sendable {
        let built: Bool
        let rails: Float
        let cut: Float
        let moved: Float
        let least: Float
        let covered: Float
    }

    nonisolated private static func measureBeginning(
        _ landmark: Map3DLandmarkRegistration, builder: inout Map3DScene.Builder, built: Set<String>,
        snapshot: RailwaySnapshot, frame: RealWorldFrame, feet: [Map3DVertex], floors: [Map3DVertex]
    ) throws -> LandmarkStep {
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let rails = try XCTUnwrap(place.rails, landmark.id).drawn
        let moved = Self.moved(landmark, place, builder, frame)
        func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
        let least = feet.map(ground).min()!, covered = floors.map { ground($0) - $0.z }.max()!
        return LandmarkStep(built: built.contains(landmark.id), rails: rails, cut: place.share, moved: moved, least: least, covered: covered)
    }

    nonisolated private static func inspectScenarioLandmark(
        scenarioName name: String, world: GameWorld, snapshot: RailwaySnapshot, frame: RealWorldFrame,
        heights: HeightGrid?, railways: RealRailways?, shared: Map3DSharedBuild,
        landmark: Map3DLandmarkRegistration, traID: String, bought: Bool,
        roads: [[Map3DBaseMap.Point]], buildings: [Map3DFootprints.Building]
    ) throws -> ScenarioReport {
        let what = "\(name): \(landmark.id)"
        var (builder, built) = try Self.buildScene(round: landmark, world: world, heights: heights,
                                                   railways: railways, snapshot: snapshot, frame: frame, shared: shared)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let moved = Self.moved(landmark, place, builder, frame)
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
        let (streetUnder, streetLeast) = Self.inspectStreets(landmark, &builder, place, roads: roads, reach: (180, 115))
        let (gone, drawn, conflict) = Self.inspectBuildings(landmark, &builder, place, frame, buildings: buildings, limit: 250)
        return ScenarioReport(
            scenarioName: name, landmarkID: landmark.id, isTRA: landmark.id == traID, what: what,
            built: built.contains(landmark.id), railsDrawn: place.rails?.drawn, share: place.share, moved: moved,
            stands: place.stands, intrusions: intrusions, bought: bought, gameStationNames: games.map(\.name),
            gameChecks: gameChecks, houseInPlan: houseInPlan, exitInPlan: exitInPlan, streetUnder: streetUnder,
            streetLeast: streetLeast, buildingsGone: gone, buildingsDrawn: drawn, buildingConflict: conflict
        )
    }

    nonisolated static func inspectStreets(
        _ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder,
        _ place: Map3DScene.Builder.StationLandmarkPlace, roads: [[Map3DBaseMap.Point]],
        reach: (east: Float, north: Float)
    ) -> (under: Int, least: Float) {
        let stood = [true, false].map { IndexedMesh(place.stood(landmark.model(full: $0))) }
        var under = 0, least = Float.infinity
        for road in roads {
            for (a, b) in zip(road, road.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                    guard abs(at.x - place.centre.x) < reach.east, abs(at.z - place.centre.z) < reach.north else { continue }
                    var lowest: Float?
                    for mesh in stood {
                        if let y = mesh.lowest(over: at) { lowest = min(lowest ?? .infinity, y) }
                    }
                    guard let lowest else { continue }
                    under += 1
                    least = min(least, lowest - builder.drawnGround(x: at.x, z: at.z))
                }
            }
        }
        return (under, least)
    }

    /// The middles of the map's buildings within `limit` m of its origin that
    /// are not drawn beside it, and of those that are: each clear of it.
    nonisolated static func inspectBuildings(
        _ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder,
        _ place: Map3DScene.Builder.StationLandmarkPlace, _ frame: RealWorldFrame,
        buildings: [Map3DFootprints.Building], limit: Float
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
            guard abs(middle.x) < limit, abs(middle.y) < limit else { continue }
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

    // MARK: -

    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    /// Buys `system`'s Wuri by itself, as its pin's card does.
    private static func buyWuri(_ system: String, on session: GameSession) throws {
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station("烏日", in: system)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
    }

    /// How far it was moved across the tracks, metres.
    nonisolated private static func moved(_ landmark: Map3DLandmarkRegistration, _ place: Map3DScene.Builder.StationLandmarkPlace,
                                          _ builder: Map3DScene.Builder, _ frame: RealWorldFrame) -> Float {
        let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: spot.x, y: spot.y, height: 0)
        return hypot(place.centre.x - origin.x, place.centre.z - origin.z)
    }

    /// Exact nonisolated copy of ``Map3DStationLandmarksTests/built(round:world:heights:railways:reach:)``.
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

    nonisolated static func warmedShared(
        world: GameWorld, snapshot: RailwaySnapshot, frame: RealWorldFrame, railways: RealRailways?
    ) -> Map3DSharedBuild {
        let shared = Map3DSharedBuild()
        _ = shared.samples(of: snapshot)
        _ = shared.highSpeedTrack(in: world)
        _ = shared.trackKinds(of: snapshot, world: world)
        _ = shared.guideways(of: snapshot, world: world)
        if let railways {
            let key = Map3DSharedBuild.RealKey(railways, frame: frame)
            _ = shared.lineBoxes(of: railways, frame: frame)
            if let tracks = railways.tracks { _ = shared.trackBoxes(of: tracks, key: key, frame: frame) }
        }
        return shared
    }

    /// A new game begun `east` and `north` metres from TRA's.
    nonisolated private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let origin = Map3DWuriTRAStation.registration
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: origin.latitude + north / degree,
                                             longitudeDegrees: origin.longitude + east / (degree * cos(origin.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    struct IndexedMesh: Sendable {
        struct Tri: Sendable {
            let minX, maxX, minZ, maxZ: Float
            let ax, ay, az, bx, by, bz, cx, cy, cz, area: Float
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
                                    ax: a.x, ay: a.y, az: a.z, bx: b.x, by: b.y, bz: b.z, cx: c.x, cy: c.y, cz: c.z, area: area))
                }
            }
            (minX, maxX, minZ, maxZ, tris) = (loX, hiX, loZ, hiZ, list)
        }

        func lowest(over at: Map3DPoint) -> Float? {
            guard at.x >= minX, at.x <= maxX, at.z >= minZ, at.z <= maxZ else { return nil }
            var found: Float?
            for t in tris where at.x >= t.minX && at.x <= t.maxX && at.z >= t.minZ && at.z <= t.maxZ {
                let v = ((at.x - t.ax) * (t.cz - t.az) - (at.z - t.az) * (t.cx - t.ax)) / t.area
                let w = ((t.bx - t.ax) * (at.z - t.az) - (t.bz - t.az) * (at.x - t.ax)) / t.area
                guard v >= 0, w >= 0, v + w <= 1 else { continue }
                found = min(found ?? .infinity, t.ay + (t.by - t.ay) * v + (t.cy - t.ay) * w)
            }
            return found
        }
    }

    private final class WorkerPool<T: Sendable>: @unchecked Sendable {
        let lock = NSLock()
        var next = 0
        var results: [Result<T, Error>?]
        init(_ count: Int) { results = Array(repeating: nil, count: count) }
        func take(_ count: Int) -> Int? { lock.withLock { guard next < count else { return nil }; defer { next += 1 }; return next } }
        func store(_ index: Int, _ result: Result<T, Error>) { lock.withLock { results[index] = result } }
    }

    nonisolated static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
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

    /// The lowest of `mesh` right over `at` that is over the street (upright
    /// faces are over nothing).
    nonisolated static func lowest(of mesh: Map3DMesh, over at: Map3DPoint) -> Float? {
        var lowest: Float?
        for i in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let a = mesh.vertices[Int(mesh.indices[i])], b = mesh.vertices[Int(mesh.indices[i + 1])], c = mesh.vertices[Int(mesh.indices[i + 2])]
            guard min(a.x, b.x, c.x) <= at.x, max(a.x, b.x, c.x) >= at.x, min(a.z, b.z, c.z) <= at.z, max(a.z, b.z, c.z) >= at.z else { continue }
            let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
            guard abs(area) > 1e-4 else { continue }
            let v = ((at.x - a.x) * (c.z - a.z) - (at.z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (at.z - a.z) - (b.z - a.z) * (at.x - a.x)) / area
            guard v >= 0, w >= 0, v + w <= 1 else { continue }
            lowest = min(lowest ?? .infinity, a.y + (b.y - a.y) * v + (c.y - a.y) * w)
        }
        return lowest
    }

    nonisolated static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }
}
