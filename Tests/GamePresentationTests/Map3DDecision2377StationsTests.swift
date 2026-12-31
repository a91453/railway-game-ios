import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2377: the high-speed Changhua, Yunlin and Chiayi, the studio's
/// models: as they were passed; their feet in the ground and their floors out
/// of it wherever the game began; each on the line's rails, nothing bought,
/// the station by itself, the whole line and the demo's, with nothing in the
/// trains' room, its platforms beside the trains and none of the game's own
/// buildings and platforms in it; no street through any of them; and of the
/// real buildings only their own not drawn again.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2377StationsTests: XCTestCase {
    private typealias Place = Map3DScene.Builder.StationLandmarkPlace

    private enum Laid: Sendable { case nothing, alone, line }

    private struct Site: Sendable {
        let name: String
        let landmark: Map3DLandmarkRegistration
        /// Its two platforms' edges beside the tracks on the model, south to
        /// north, metres east and north.
        let edges: [[SIMD2<Float>]]
        /// The box round its model.
        let box: [Float]
        let triangles: (near: Int, far: Int)
        let glass: UInt32
    }

    /// Read-only bundle transferred from worker thread to `@MainActor` cache
    /// once built; never mutated after creation.
    private struct OriginScene: @unchecked Sendable {
        let name: String
        let world: GameWorld
        let builder: Map3DScene.Builder
        let built: Set<String>
    }

    // MARK: - Read-only shared worlds, origin scenes, and tiles (decision 2467)

    private static var sharedWholeTaiwan: GameSession?
    private static var sharedOrigins: [String: OriginScene] = [:]
    private static var sharedBaseMap: BaseMapTiles?
    private static var sharedFootprints: FootprintTiles?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedWholeTaiwan = nil
            sharedOrigins = [:]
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

    private static func originScenes(heights: HeightGrid?, railways: RealRailways?) throws -> [OriginScene] {
        let missing = sites.filter { sharedOrigins[$0.name] == nil }
        if !missing.isEmpty {
            let built = try parallel(missing.count) { index -> OriginScene in
                let site = missing[index]
                let world = try Self.world(at: site.landmark, east: 0, north: 0)
                let (builder, ids) = try Self.built(site, world: world, heights: heights, railways: railways)
                return OriginScene(name: site.name, world: world, builder: builder, built: ids)
            }
            for item in built { sharedOrigins[item.name] = item }
        }
        return sites.map { sharedOrigins[$0.name]! }
    }

    private static let changhua = Site(name: "彰化", landmark: Map3DChanghuaHSRStation.registration,
                                       edges: [[.init(-122.31, -116.52), .init(150.43, 65.31)], [.init(-109.38, -135.92), .init(163.37, 45.91)]],
                                       box: [-126.97, 168.01, -142.83, 72.25, 0, 24.62], triangles: (8_668, 2_916), glass: Map3DPalette.paneSky)
    private static let yunlin = Site(name: "雲林", landmark: Map3DYunlinHSRStation.registration,
                                     edges: [[.init(-91.42, -162.42), .init(22.39, 162.74)], [.init(-70.42, -169.13), .init(42.93, 154.71)]],
                                     box: [-98.53, 66.17, -171.67, 165.27, 0, 23.06], triangles: (8_276, 3_604), glass: Map3DPalette.patinaGreen)
    private static let chiayi = Site(name: "嘉義", landmark: Map3DChiayiHSRStation.registration,
                                     edges: [[.init(35.84, -165.12), .init(51.12, 164.43)], [.init(57.94, -166.14), .init(73.21, 163.41)]],
                                     box: [23.67, 80.76, -166.5, 164.95, 0, 23.9], triangles: (5_416, 2_304), glass: Map3DPalette.paneSky)
    private static let sites = [changhua, yunlin, chiayi]
    private static let hall = Map3DChiayiHSRStation.hall

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright panes are
    /// glass; and no other model of the stations.
    func testTheModelsAreTheStudios() throws {
        let models: [(Map3DLandmarkRegistration, [Float], (near: Int, far: Int), UInt32)] = Self.sites.map { ($0.landmark, $0.box, $0.triangles, $0.glass) }
            + [(Self.hall, [-48.91, 48.91, -71.02, 71.02, 0, 15.76], (4_356, 1_816), Map3DPalette.paneSky)]
        for (landmark, box, triangles, pane) in models {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
            XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - landmark.latitude, $0.origin.longitude - landmark.longitude) < 0.005 },
                         "the study it replaces")
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? triangles.near : triangles.far, name)
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()], box) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
                }
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
                XCTAssertFalse(glass.isEmpty, name)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == pane && abs($0.nz) < 0.7 }, name)
                let lit = Set(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
                XCTAssertEqual(lit, Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                print("DECISION-2377 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)), glass \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.curtainGlass)) of it")
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, and the station
    /// stands on its line's rails, whole.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        struct StepResult: Sendable {
            let siteIndex: Int
            let step: Int
            let rails: Float
            let share: Float
            let pieces: [(id: String, built: Bool, feet: Float, floorsMin: Float, floorsMax: Float)]
        }

        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let sites = Self.sites, chiayiID = Self.chiayi.landmark.id, hall = Self.hall
        let origins = try Self.originScenes(heights: heights, railways: railways)
        let firstResults: [StepResult] = try sites.enumerated().map { index, site in
            var builder = origins[index].builder
            let measured = try Self.measureBeginningStep(site: site, step: 0, world: origins[index].world,
                                                         builder: &builder, built: origins[index].built,
                                                         chiayiID: chiayiID, hall: hall)
            return StepResult(siteIndex: index, step: 0, rails: measured.rails, share: measured.share, pieces: measured.pieces)
        }
        let jobs: [(siteIndex: Int, step: Int)] = sites.indices.flatMap { siteIndex in (1..<16).map { (siteIndex, $0) } }
        let restResults = try Self.parallel(jobs.count) { jobIndex -> StepResult in
            let (siteIndex, step) = jobs[jobIndex]
            let site = sites[siteIndex]
            let world = try Self.world(at: site.landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            var (builder, built) = try Self.built(site, world: world, heights: heights, railways: railways)
            let measured = try Self.measureBeginningStep(site: site, step: step, world: world,
                                                         builder: &builder, built: built,
                                                         chiayiID: chiayiID, hall: hall)
            return StepResult(siteIndex: siteIndex, step: step, rails: measured.rails, share: measured.share, pieces: measured.pieces)
        }
        let bySite = Dictionary(grouping: firstResults + restResults, by: \.siteIndex)
        for (index, site) in sites.enumerated() {
            var least: [String: Float] = [:], covered: [String: Float] = [:], bare: [String: Float] = [:], cut: Float = 0, rails: [Float] = []
            for entry in (bySite[index] ?? []).sorted(by: { $0.step < $1.step }) {
                rails.append(entry.rails)
                cut = max(cut, entry.share)
                for piece in entry.pieces {
                    XCTAssertTrue(piece.built, "\(piece.id) beginning \(entry.step)")
                    least[piece.id] = min(least[piece.id] ?? .infinity, piece.feet)
                    covered[piece.id] = max(covered[piece.id] ?? -.infinity, piece.floorsMax)
                    bare[piece.id] = max(bare[piece.id] ?? -.infinity, -piece.floorsMin)
                }
            }
            print("DECISION-2377 \(site.name): feet \(least) m in the ground, the ground \(covered) m over a floor and \(bare) m under one, \(cut) cut away, rails \(rails.min()!)–\(rails.max()!)")
            for (id, depth) in least { XCTAssertGreaterThan(depth, 0.3, "\(id): a foot in the air") }
            XCTAssertLessThan(cut, 0.015, "\(site.name): cut away for the trains")
        }
    }

    func testBeforeAnythingIsBought() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let origins = try Self.originScenes(heights: heights, railways: railways)
        let sites = Self.sites, chiayiID = Self.chiayi.landmark.id, hall = Self.hall
        let reports = try Self.parallel(sites.count) { index in
            var builder = origins[index].builder
            return try Self.inspectBuilt(
                sites[index], label: "nothing", laid: .nothing, world: origins[index].world, builder: &builder, built: origins[index].built,
                baseTiles: baseTiles, footTiles: footTiles, chiayiID: chiayiID, hall: hall
            )
        }
        for report in reports { assertSiteReport(report) }
    }

    /// Each station by itself, as its pin's card sells it.
    func testBoughtByThemselves() throws {
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let sites = Self.sites, chiayiID = Self.chiayi.landmark.id, hall = Self.hall
        let inputs: [(Site, GameWorld, HeightGrid?, RealRailways?)] = try sites.map { site in
            let session = try Self.wholeTaiwan().copy()
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(site.name, in: "thsr_sched")
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "thsr_sched")), session.message?.text ?? "")
            _ = session.kept()
            return (site, session.world, session.heights, session.railways)
        }
        let reports = try Self.parallel(inputs.count) { index in
            let (site, world, heights, railways) = inputs[index]
            var (builder, built) = try Self.built(site, world: world, heights: heights, railways: railways)
            return try Self.inspectBuilt(
                site, label: "the station alone", laid: .alone, world: world, builder: &builder, built: built,
                baseTiles: baseTiles, footTiles: footTiles, chiayiID: chiayiID, hall: hall
            )
        }
        for report in reports { assertSiteReport(report) }
    }

    func testWithTheLineBought() throws {
        let session = try Self.wholeTaiwan().copy()
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: session)
        _ = session.kept()
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let world = session.world, heights = session.heights, railways = session.railways
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
        let sites = Self.sites, chiayiID = Self.chiayi.landmark.id, hall = Self.hall
        let reports = try Self.parallel(sites.count) { index in
            let site = sites[index]
            var (builder, built) = try Self.built(site, world: world, heights: heights, railways: railways,
                                                  snapshot: snapshot, frame: frame, shared: shared)
            return try Self.inspectBuilt(
                site, label: "the line", laid: .line, world: world, builder: &builder, built: built,
                snapshot: snapshot, frame: frame, baseTiles: baseTiles, footTiles: footTiles, chiayiID: chiayiID, hall: hall
            )
        }
        for report in reports { assertSiteReport(report) }
    }

    func testInTheDemo() throws {
        let world = try HighSpeedDemoTests.opened.get(), railways = try HighSpeedDemoTests.railways(), heights = HighSpeedDemoTests.heights
        let baseTiles = try Self.baseMapTiles(), footTiles = try Self.footprintTiles()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
        let sites = Self.sites, chiayiID = Self.chiayi.landmark.id, hall = Self.hall
        let reports = try Self.parallel(sites.count) { index in
            let site = sites[index]
            var (builder, built) = try Self.built(site, world: world, heights: heights, railways: railways,
                                                  snapshot: snapshot, frame: frame, shared: shared)
            return try Self.inspectBuilt(
                site, label: "the demo", laid: .line, world: world, builder: &builder, built: built,
                snapshot: snapshot, frame: frame, baseTiles: baseTiles, footTiles: footTiles, chiayiID: chiayiID, hall: hall
            )
        }
        for report in reports { assertSiteReport(report) }
    }

    // MARK: -

    private struct PieceReport: Sendable {
        let id: String
        let built: Bool
        let feet: Float
        let floorsMin: Float
        let floorsMax: Float
    }

    private struct StreetReport: Sendable {
        let landmarkID: String
        let under: Int
        let least: Float
        let low: [String]
    }

    private struct SiteReport: Sendable {
        let siteName: String
        let name: String
        let laid: Laid
        let expectedRailHeight: Float
        let builtLandmark: Bool
        let rails: Float
        let share: Float
        let moved: Float
        let intrusions: [Float]
        let gaps: [ClosedRange<Float>]
        let gameStationNames: [String]
        let gameChecks: [(underLandmark: Bool, laidPlatforms: Bool)]
        let houseInPlan: Bool
        let exitInPlan: Bool
        let pieces: [PieceReport]
        let hallOffset: (dx: Float, dz: Float)?
        let hallIntrusions: [Float]
        let streets: [StreetReport]
        let buildingGoneLogs: [String]
        let buildingGone: [SIMD2<Float>]
        let buildingDrawn: Int
        let buildingConflicts: [(middle: SIMD2<Float>, inside: Int)]
    }

    private func assertSiteReport(_ r: SiteReport) {
        let name = r.name
        XCTAssertTrue(r.builtLandmark, name)
        for intrusion in r.intrusions {
            XCTAssertEqual(intrusion, 0, accuracy: 0.05, "\(name): m² in the trains' room")
        }
        print("DECISION-2377 \(name): rails \(r.rails) m over the foot (\(r.expectedRailHeight)), \(r.share) cut away, moved \(r.moved) m,",
              "the platforms \(r.gaps) m from their tracks' middles")
        XCTAssertLessThan(r.share, [.line: 0.0001, .alone: 0.006, .nothing: 0.015][r.laid]!, "\(name): cut away for the trains")
        XCTAssertEqual(r.rails, r.expectedRailHeight, accuracy: r.laid == .nothing ? 0.95 : 0.3, "\(name): stretched")
        if r.laid == .line {
            for gap in r.gaps {
                XCTAssertGreaterThan(gap.lowerBound, 1.9, "\(name): a train scrapes its platform")
                XCTAssertLessThan(gap.upperBound, 3.2, "\(name): too far from the platform")
            }
            // Yunlin's stands where the line passes, as any station's model may.
            XCTAssertLessThan(r.moved, r.siteName == "雲林" ? 5 : 0.02, "\(name): off its place")
        }
        print("DECISION-2377 \(name): the game's \(r.gameStationNames)")
        XCTAssertEqual(r.gameStationNames.count, r.laid == .nothing ? 0 : 1, name)
        for check in r.gameChecks {
            XCTAssertTrue(check.underLandmark, name)
            XCTAssertFalse(check.laidPlatforms, "\(name): the game's platforms")
        }
        XCTAssertFalse(r.houseInPlan, "\(name): a station house in it")
        XCTAssertFalse(r.exitInPlan, "\(name): an entrance in it")
        for piece in r.pieces {
            XCTAssertTrue(piece.built, "\(name): \(piece.id)")
            print("DECISION-2377 \(name): \(piece.id): feet \(piece.feet) m in the ground, its floors \(-piece.floorsMax)–\(-piece.floorsMin) m over it")
            XCTAssertGreaterThan(piece.feet, 0.3, "\(name): \(piece.id): a foot in the air")
        }
        if let hall = r.hallOffset {
            XCTAssertEqual(hall.dx, -16.41, accuracy: 0.05, name)
            XCTAssertEqual(hall.dz, 0.88, accuracy: 0.05, name)
            for intrusion in r.hallIntrusions {
                XCTAssertEqual(intrusion, 0, accuracy: 0.05, "\(name): the hall in the trains' room")
            }
        }
        for street in r.streets {
            print("DECISION-2377 \(name): \(street.landmarkID): streets under it: \(street.under) places, \(street.least) m; low \(street.low.count) \(street.low.prefix(6))")
            XCTAssertTrue(street.low.isEmpty, "\(name): \(street.landmarkID): a street through it")
        }
        for log in r.buildingGoneLogs { print(log) }
        for conflict in r.buildingConflicts {
            XCTAssertEqual(conflict.inside, 0, "\(name): the building round \(conflict.middle) stands in it")
        }
        print("DECISION-2377 \(name): buildings gone \(r.buildingGone), drawn \(r.buildingDrawn)")
    }

    nonisolated private static func measureBeginningStep(
        site: Site, step: Int, world: GameWorld, builder: inout Map3DScene.Builder, built: Set<String>,
        chiayiID: String, hall: Map3DLandmarkRegistration
    ) throws -> (rails: Float, share: Float, pieces: [(id: String, built: Bool, feet: Float, floorsMin: Float, floorsMax: Float)]) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = builder.stationLandmarkPlace(site.landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let rails = try XCTUnwrap(place.rails, "\(site.name) beginning \(step)").drawn
        let pieces = Self.pieces(site, place, &builder, frame: frame, chiayiID: chiayiID, hall: hall).map { landmark, centre, foot in
            let found = Self.ground(landmark, centre, foot, &builder)
            return (landmark.id, built.contains(landmark.id), found.feet, found.floors.min, found.floors.max)
        }
        return (rails, place.share, pieces)
    }

    nonisolated private static func inspectBuilt(
        _ site: Site, label: String, laid: Laid, world: GameWorld, builder: inout Map3DScene.Builder, built: Set<String>,
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil,
        baseTiles: BaseMapTiles, footTiles: FootprintTiles, chiayiID: String, hall: Map3DLandmarkRegistration
    ) throws -> SiteReport {
        let name = "\(site.name), \(label)", landmark = site.landmark
        let snapshot = snapshot ?? world.railwaySnapshot(), frame = try frame ?? XCTUnwrap(RealWorldFrame(world: world))
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: spot.x, y: spot.y, height: 0)
        let moved = hypot(place.centre.x - origin.x, place.centre.z - origin.z)
        let rails = try XCTUnwrap(place.rails?.drawn, name)
        let intrusions = [true, false].map { place.room.intrusion(of: place.mesh(landmark.model(full: $0))) }
        let gaps = site.edges.map { Self.gaps(from: $0, to: place) }
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                platform.platform.station == station.id && platform.points.contains { let p = builder.point($0); return hypot(p.x, p.z) < 150 }
            }
        }
        let gameChecks = games.map { station in
            (builder.state.stations.underStationLandmarks.contains(station.id),
             builder.state.platforms.laidPlatforms.contains { $0.station == station.id })
        }
        let houseInPlan = builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }
        let exitInPlan = builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }

        let allPieces = Self.pieces(site, place, &builder, frame: frame, chiayiID: chiayiID, hall: hall)
        var pieceReports: [PieceReport] = [], meshes: [(Map3DLandmarkRegistration, [Map3DMesh])] = []
        for (piece, centre, foot) in allPieces {
            let found = Self.ground(piece, centre, foot, &builder)
            pieceReports.append(PieceReport(id: piece.id, built: built.contains(piece.id), feet: found.feet,
                                            floorsMin: found.floors.min, floorsMax: found.floors.max))
            meshes.append((piece, piece.id == landmark.id ? [true, false].map { place.stood(piece.model(full: $0)) }
                                                          : [true, false].map { piece.model(full: $0).placed(origin: centre, ground: foot, rotation: 0) }))
        }
        let hallOffset: (Float, Float)? = meshes.count > 1 ? (allPieces[1].1.x - origin.x, allPieces[1].1.z - origin.z) : nil
        let hallIntrusions: [Float] = meshes.count > 1 ? meshes[1].1.map { place.room.intrusion(of: $0) } : []
        let streets = Self.inspectStreets(meshes, &builder, frame, baseTiles: baseTiles)
        let (goneLogs, gone, drawn, conflicts) = Self.inspectBuildings(meshes, &builder, frame, name, footTiles: footTiles)
        return SiteReport(
            siteName: site.name, name: name, laid: laid, expectedRailHeight: landmark.station!.railHeight!,
            builtLandmark: built.contains(landmark.id), rails: rails, share: place.share, moved: moved,
            intrusions: intrusions, gaps: gaps, gameStationNames: games.map(\.name), gameChecks: gameChecks,
            houseInPlan: houseInPlan, exitInPlan: exitInPlan, pieces: pieceReports, hallOffset: hallOffset,
            hallIntrusions: hallIntrusions, streets: streets, buildingGoneLogs: goneLogs, buildingGone: gone,
            buildingDrawn: drawn, buildingConflicts: conflicts
        )
    }

    /// The streets that run under them: how much room they leave.
    nonisolated private static func inspectStreets(
        _ meshes: [(landmark: Map3DLandmarkRegistration, meshes: [Map3DMesh])], _ builder: inout Map3DScene.Builder,
        _ frame: RealWorldFrame, baseTiles: BaseMapTiles
    ) -> [StreetReport] {
        let roads = Map3DBaseMap(tiles: baseTiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads
        return meshes.map { landmark, meshes in
            let indexed = meshes.map(IndexedMesh.init)
            var under = 0, least = Float.infinity, low: [String] = []
            for road in roads {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                    for step in 0..<steps {
                        let t = Float(step) / Float(steps)
                        let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                        guard hypot(at.x, at.z) < 200 else { continue }
                        var lowest: Float?
                        for mesh in indexed {
                            if let y = mesh.lowest(over: at) { lowest = min(lowest ?? .infinity, y) }
                        }
                        guard let lowest else { continue }
                        let room = lowest - builder.drawnGround(x: at.x, z: at.z)
                        under += 1
                        least = min(least, room)
                        if room < 4.5 { low.append("\(road.kind) \(Int(at.x)) \(Int(-at.z)) \(room)") }
                    }
                }
            }
            return StreetReport(landmarkID: landmark.id, under: under, least: least, low: low)
        }
    }

    nonisolated private static func inspectBuildings(
        _ meshes: [(landmark: Map3DLandmarkRegistration, meshes: [Map3DMesh])], _ builder: inout Map3DScene.Builder,
        _ frame: RealWorldFrame, _ name: String, footTiles: FootprintTiles
    ) -> (goneLogs: [String], gone: [SIMD2<Float>], drawn: Int, conflicts: [(SIMD2<Float>, Int)]) {
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        let points = Array(Set(meshes.flatMap(\.meshes).flatMap(\.vertices).map { SIMD2($0.x, -$0.z) }))
        var goneLogs: [String] = [], gone: [SIMD2<Float>] = [], drawn = 0, conflicts: [(SIMD2<Float>, Int)] = []
        for building in Map3DFootprints(tiles: footTiles, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard hypot(middle.x, middle.y) < 260 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            var low = ring[0], high = ring[0]
            for p in ring.dropFirst() { low = pointwiseMin(low, p); high = pointwiseMax(high, p) }
            var inside = 0
            for p in points where p.x >= low.x && p.x <= high.x && p.y >= low.y && p.y <= high.y {
                if Self.inside(p, ring) { inside += 1 }
            }
            if triangles(alone) == placed {
                gone.append(middle)
                goneLogs.append("DECISION-2377 \(name): gone \(middle), \(inside) of its corners in it")
            } else {
                drawn += 1
                if inside != 0 { conflicts.append((middle, inside)) }
            }
        }
        return (goneLogs, gone, drawn, conflicts)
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

    // MARK: -

    /// The station and what stands with it (Chiayi's hall): where the middle
    /// and the foot of each are.
    nonisolated private static func pieces(
        _ site: Site, _ place: Place, _ builder: inout Map3DScene.Builder,
        frame: RealWorldFrame, chiayiID: String, hall: Map3DLandmarkRegistration
    ) -> [(Map3DLandmarkRegistration, Map3DPoint, Float)] {
        var pieces = [(site.landmark, place.centre, place.ground)]
        if site.landmark.id == chiayiID {
            let at = frame.worldPosition(latitude: hall.latitude, longitude: hall.longitude)
            let centre = builder.point(x: at.x, y: at.y, height: 0)
            pieces.append((hall, centre, max(builder.drawnGround(x: centre.x, z: centre.z), hall.baseHeight) - hall.sink))
        }
        return pieces
    }

    /// How deep its shallowest foot is in the ground, and how far the ground
    /// is over its floors and paving near the street.
    nonisolated private static func ground(_ landmark: Map3DLandmarkRegistration, _ centre: Map3DPoint, _ foot: Float,
                                           _ builder: inout Map3DScene.Builder) -> (feet: Float, floors: (min: Float, max: Float)) {
        func over(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: centre.x + vertex.x, z: centre.z - vertex.y) - foot }
        let near = landmark.model(full: true).vertices
        let feet = (near + landmark.model(full: false).vertices).filter { $0.z < 0.01 }.map(over).min()!
        let floors = near.filter { $0.nz > 0.9 && $0.z > landmark.sink - 0.6 && $0.z < landmark.sink + 1.2 }.map { over($0) - $0.z }
        return (feet, (floors.min() ?? 0, floors.max() ?? 0))
    }

    /// How far, least and most, every metre of `edge` is from the middle of
    /// the nearest track drawn there.
    nonisolated private static func gaps(from edge: [SIMD2<Float>], to place: Place) -> ClosedRange<Float> {
        var least = Float.infinity, most: Float = 0
        let a = edge[0], b = edge[1], length = hypot(b.x - a.x, b.y - a.y)
        for step in 0...Int(length) {
            let p = a + (b - a) * (Float(step) / length), at = Map3DPoint(place.centre.x + p.x, 0, place.centre.z - p.y)
            let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
            (least, most) = (min(least, gap), max(most, gap))
        }
        return least...max(least, most)
    }

    /// The scene round the station, its ground levelled as the game's is.
    nonisolated private static func built(
        _ site: Site, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil, shared: Map3DSharedBuild? = nil
    ) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try frame ?? XCTUnwrap(RealWorldFrame(world: world)), snapshot = snapshot ?? world.railwaySnapshot()
        let at = frame.worldPosition(latitude: site.landmark.latitude, longitude: site.landmark.longitude), reach = 600 * Double(WorldCoordinate.unitsPerMetre)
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

    nonisolated private static func warmedShared(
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

    /// A new game begun `east` and `north` metres from it.
    nonisolated private static func world(at landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }
}
