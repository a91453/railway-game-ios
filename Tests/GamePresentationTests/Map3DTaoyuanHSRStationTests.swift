import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2248: High Speed Rail Taoyuan and the Airport MRT's A18, the
/// studio's model in two halves: as it was passed; where the studio measured
/// them from one another; their feet in the ground wherever the game began;
/// of the real buildings only their own not drawn again; A18 over the real
/// tracks and the hall at its own height, over the lines and stations bought
/// there, whichever they are, with none of the game's own buildings and
/// platforms in them and nothing of them in the trains' room.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DTaoyuanHSRStationTests: XCTestCase {
    private nonisolated static let hall = Map3DTaoyuanHSRStation.registration
    private nonisolated static let airport = Map3DTaoyuanHSRStation.airportMRT
    private nonisolated static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// The two halves' middles, metres east and north of the studio's origin.
    private static let hallMiddle = SIMD2<Float>(31.91, -52.43), airportMiddle = SIMD2<Float>(-34.70, 31.33)

    // MARK: - Shared immutable data, parallel builds, and teardown (decision 2542)

    private typealias Crew = Map3DFarViewTests.Crew

    private struct Laid: @unchecked Sendable {
        let snapshot: RailwaySnapshot
        let frame: RealWorldFrame
        let builder: Map3DScene.Builder
        let built: Set<String>

        var own: Map3DScene.Builder {
            var own = builder
            own.shared = Map3DSharedBuild()
            return own
        }
    }

    private struct ModelData: Sendable {
        let hallNear: LandmarkMesh
        let hallFar: LandmarkMesh
        let airportNear: LandmarkMesh
        let airportFar: LandmarkMesh
        let hallFeet: [Map3DVertex]
        let airportFeet: [Map3DVertex]
    }

    private struct BeginningResult: Sendable {
        let hallRailsIsNil: Bool
        let airportRailsIsNotNil: Bool
        let dx: Float
        let dz: Float
        let step: Float
        let hallBuilt: Bool
        let airportBuilt: Bool
        let maxShare: Float
        let least: Float
        let over: Float
        let laid: Laid?
    }

    private struct StationCheck: Sendable {
        let name: String
        let underLandmark: Bool
        let laidPlatformCount: Int
    }

    private struct LineCheckResult: Sendable {
        let hallBuilt: Bool
        let airportBuilt: Bool
        let intrusions: [(landmarkID: String, intrusion: Float)]
        let hallShare: Float
        let airportShare: Float
        let airportRailsModel: Float?
        let airportRailsDrawn: Float?
        let stations: [StationCheck]
        let hasHouseInPlan: Bool
        let hasExitInPlan: Bool
    }

    private static var cachedModels: ModelData?
    private static var cachedRailways: RealRailways?
    private static var cachedHeights: HeightGrid?
    private static var cachedOriginLaid: Laid?
    private static var activeCrew: Crew?

    override class func tearDown() {
        MainActor.assumeIsolated {
            activeCrew?.end()
            activeCrew = nil
            cachedOriginLaid = nil
            cachedHeights = nil
            cachedRailways = nil
            cachedModels = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func models() -> ModelData {
        if let cachedModels { return cachedModels }
        let hallNear = hall.model(full: true), hallFar = hall.model(full: false)
        let airportNear = airport.model(full: true), airportFar = airport.model(full: false)
        let data = ModelData(
            hallNear: hallNear,
            hallFar: hallFar,
            airportNear: airportNear,
            airportFar: airportFar,
            hallFeet: [hallNear, hallFar].flatMap { $0.vertices.filter { $0.z < 0.01 } },
            airportFeet: [airportNear, airportFar].flatMap { $0.vertices.filter { $0.z < 0.01 } }
        )
        cachedModels = data
        return data
    }

    private static func railways() throws -> RealRailways {
        if let cachedRailways { return cachedRailways }
        let loaded = try BundledRealData.railways()
        cachedRailways = loaded
        return loaded
    }

    private static func heights() throws -> HeightGrid {
        if let cachedHeights { return cachedHeights }
        let loaded = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        cachedHeights = loaded
        return loaded
    }

    private static func originLaid() throws -> Laid {
        if let cachedOriginLaid { return cachedOriginLaid }
        let built = try Self.laid(world: Self.world(east: 0, north: 0), heights: Self.heights(), railways: Self.railways()) { false }
        cachedOriginLaid = built
        return built
    }

    private static func withCrew<T>(_ body: @MainActor (Crew) throws -> T) throws -> T {
        let crew = Crew()
        activeCrew = crew
        defer {
            crew.end()
            if activeCrew === crew { activeCrew = nil }
        }
        return try body(crew)
    }

    /// As ``GameSession/copy()``, via the blank session so assigning heights
    /// does not re-scan every kilometre of already-laid track.
    private static func copy(_ session: GameSession, from blank: GameSession) -> GameSession {
        let copy = blank.copy()
        copy.world = session.world
        copy.buyableRealLinesMemo = session.buyableRealLinesMemo
        return copy.kept()
    }

    /// ``Map3DStationLandmarksTests/built(round:world:heights:railways:reach:)``
    /// step for step, off the main actor.
    private nonisolated static func laid(
        world: GameWorld,
        heights: HeightGrid?,
        railways: RealRailways?,
        isCancelled: () -> Bool
    ) throws -> Laid {
        func checkCancel() throws { if isCancelled() { throw CancellationError() } }
        try checkCancel()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = frame.worldPosition(latitude: hall.latitude, longitude: hall.longitude)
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
        return Laid(snapshot: snapshot, frame: frame, builder: builder, built: built)
    }

    private nonisolated static func measureBeginning(
        _ beginning: Int,
        existingOrigin: Laid?,
        heights: HeightGrid,
        railways: RealRailways,
        models: ModelData,
        isCancelled: () -> Bool
    ) throws -> BeginningResult {
        let laid: Laid
        if beginning == 0, let existingOrigin {
            laid = existingOrigin
        } else {
            let world = try Self.world(east: Double(beginning % 4) * 16, north: Double(beginning / 4) * 16)
            laid = try Self.laid(world: world, heights: heights, railways: railways, isCancelled: isCancelled)
        }
        if isCancelled() { throw CancellationError() }
        var builder = laid.own
        let places = [hall, airport].map { builder.stationLandmarkPlace($0, snapshot: laid.snapshot, frame: laid.frame) }
        var least = Float.infinity, over = -Float.infinity, share = Float(0)
        for (feet, place) in [(models.hallFeet, places[0]), (models.airportFeet, places[1])] {
            share = max(share, place.share)
            for foot in feet {
                let ground = builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - place.ground
                least = min(least, ground)
                over = max(over, ground)
            }
        }
        return BeginningResult(
            hallRailsIsNil: places[0].rails == nil,
            airportRailsIsNotNil: places[1].rails != nil,
            dx: places[1].centre.x - places[0].centre.x,
            dz: places[0].centre.z - places[1].centre.z,
            step: abs(places[0].ground - places[1].ground),
            hallBuilt: laid.built.contains(hall.id),
            airportBuilt: laid.built.contains(airport.id),
            maxShare: share,
            least: least,
            over: over,
            laid: beginning == 0 && existingOrigin == nil ? laid : nil
        )
    }

    private nonisolated static func measureLineCheck(
        world: GameWorld,
        heights: HeightGrid?,
        railways: RealRailways?,
        models: ModelData,
        isCancelled: () -> Bool
    ) throws -> LineCheckResult {
        let laid = try Self.laid(world: world, heights: heights, railways: railways, isCancelled: isCancelled)
        if isCancelled() { throw CancellationError() }
        var builder = laid.own
        let snapshot = laid.snapshot, frame = laid.frame
        let places = [hall, airport].map { builder.stationLandmarkPlace($0, snapshot: snapshot, frame: frame) }
        var intrusions: [(landmarkID: String, intrusion: Float)] = []
        for (landmarkID, meshes, place) in [
            (hall.id, [models.hallNear, models.hallFar], places[0]),
            (airport.id, [models.airportNear, models.airportFar], places[1]),
        ] {
            for mesh in meshes {
                if isCancelled() { throw CancellationError() }
                intrusions.append((landmarkID: landmarkID, intrusion: place.room.intrusion(of: place.mesh(mesh))))
            }
        }
        var stations: [StationCheck] = []
        for station in world.stations where !station.isDepot {
            let paths = snapshot.platforms.filter { $0.platform.station == station.id }.compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }
            guard paths.contains(where: { path in
                let middle = path.at(path.length / 2).point
                return hypot(middle.x - places[0].centre.x, middle.z - places[0].centre.z) < 300
            }) else { continue }
            stations.append(StationCheck(
                name: station.name,
                underLandmark: builder.state.stations.underStationLandmarks.contains(station.id),
                laidPlatformCount: builder.state.platforms.laidPlatforms.filter { $0.station == station.id }.count
            ))
        }
        let covered = { (point: Map3DPoint) in places.contains { $0.plan.covers(point) } }
        return LineCheckResult(
            hallBuilt: laid.built.contains(hall.id),
            airportBuilt: laid.built.contains(airport.id),
            intrusions: intrusions,
            hallShare: places[0].share,
            airportShare: places[1].share,
            airportRailsModel: places[1].rails?.model,
            airportRailsDrawn: places[1].rails?.drawn,
            stations: stations,
            hasHouseInPlan: builder.state.stations.houseFootprints.contains { $0.contains(where: covered) },
            hasExitInPlan: builder.state.underground.exits.values.joined().contains { covered($0.point) }
        )
    }

    /// Every triangle kept, near and far in one box; only their upright
    /// panes are glass; the fifty white columns and the roofs' rims of the
    /// hall, and A18's skylights and struts, floodlit from near and far, and
    /// little else is; the study they replace gone.
    func testTheModelsAreTheStudios() throws {
        XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - Self.hall.latitude, $0.origin.longitude - Self.hall.longitude) < 0.005 })
        var near = 0, far = 0
        let models = Self.models()
        for (landmark, triangles, meshes) in [
            (Self.hall, (5_216, 1_784), (models.hallNear, models.hallFar)),
            (Self.airport, (3_468, 1_428), (models.airportNear, models.airportFar)),
        ] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for (full, model) in [(true, meshes.0), (false, meshes.1)] {
                let name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? triangles.0 : triangles.1, name)
                if full { near += model.indices.count / 3 } else { far += model.indices.count / 3 }
                let lit = model.vertices.filter { $0.layer == Map3DVertex.floodlit }
                XCTAssertEqual(Set(lit.map(\.color)), landmark.id == Self.hall.id ? [Map3DPalette.ground, Map3DPalette.bridge] : [Map3DPalette.ground], name)
                XCTAssertLessThan(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit), 0.05, name)
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
                XCTAssertFalse(glass.isEmpty, name)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 }, name)
            }
        }
        XCTAssertEqual(near, 8_684)
        XCTAssertEqual(far, 3_212)
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with the real
    /// tracks drawn: every foot goes on down into the ground, the two halves
    /// are where the studio measured them, and nearly nothing of A18 is cut.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try Self.railways(), heights = try Self.heights(), models = Self.models()
        let existingOrigin = Self.cachedOriginLaid
        let results = try Self.withCrew { crew in
            let jobs = (0..<16).map { beginning in
                crew.job { isCancelled in
                    try Self.measureBeginning(
                        beginning,
                        existingOrigin: beginning == 0 ? existingOrigin : nil,
                        heights: heights,
                        railways: railways,
                        models: models,
                        isCancelled: isCancelled
                    )
                }
            }
            return try jobs.map { try $0.get() }
        }
        if Self.cachedOriginLaid == nil, let builtOrigin = results[0].laid {
            Self.cachedOriginLaid = builtOrigin
        }
        var least = Float.infinity, over = -Float.infinity, share = Float(0), step = Float(0)
        for result in results {
            XCTAssertTrue(result.hallRailsIsNil)
            XCTAssertTrue(result.airportRailsIsNotNil)
            XCTAssertEqual(result.dx, Self.airportMiddle.x - Self.hallMiddle.x, accuracy: 0.1)
            XCTAssertEqual(result.dz, Self.airportMiddle.y - Self.hallMiddle.y, accuracy: 0.1)
            step = max(step, result.step)
            XCTAssertTrue(result.hallBuilt)
            XCTAssertTrue(result.airportBuilt)
            share = max(share, result.maxShare)
            least = min(least, result.least)
            over = max(over, result.over)
        }
        // Measured: 0.33 m in the ground at least and 2.96 m at most; 1.0 %
        // of A18, a sliver of its trackbed; 1.08 m.
        XCTAssertGreaterThan(least, 0.2, "in the air")
        XCTAssertLessThan(over, 3.2, "buried")
        XCTAssertLessThan(share, 0.02, "cut")
        XCTAssertLessThan(step, 1.3, "the halves' floors apart")
    }

    /// Of the map's buildings only the station's own eight are not drawn
    /// again: the hall, A18, the four corners' shelters, the way between the
    /// two and the northern exit. The building beside that exit stays, and
    /// none that stays is under anything of theirs.
    func testOnTheMap() throws {
        let laid = try Self.originLaid()
        var builder = laid.own
        let frame = laid.frame, snapshot = laid.snapshot
        let places = [Self.hall, Self.airport].map { builder.stationLandmarkPlace($0, snapshot: snapshot, frame: frame) }
        let origin = SIMD2(places[0].centre.x, -places[0].centre.z) - Self.hallMiddle
        let models = Self.models()
        var points: Set<SIMD2<Float>> = []
        for (meshes, middle) in [([models.hallNear, models.hallFar], Self.hallMiddle), ([models.airportNear, models.airportFar], Self.airportMiddle)] {
            for mesh in meshes { points.formUnion(mesh.vertices.map { SIMD2($0.x, $0.y) + middle }) }
        }
        let tiles = try FootprintTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_buildings.pmtiles"),
                                                  options: .alwaysMapped))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], drawn: [SIMD2<Float>] = []
        for building in Map3DFootprints(tiles: tiles, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { corner -> SIMD2<Float> in
                let p = builder.point(x: corner.x, y: corner.y, height: 0)
                return SIMD2(p.x, -p.z) - origin
            }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 350, abs(middle.y) < 350 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if Self.triangles(alone) == placed { gone.append(middle) } else {
                drawn.append(middle)
                XCTAssertFalse(points.contains { Self.inside($0, ring) }, "the building round \(middle) stands in them")
            }
        }
        let own: [SIMD2<Float>] = [.init(29.9, -50.1), .init(-25.0, 22.8), .init(-54.3, -90.5), .init(15.8, -126.9), .init(107.7, -24.4), .init(52.2, 27.4),
                                   .init(-21.5, -30.1), .init(-74.1, 26.6)]
        XCTAssertEqual(gone.count, own.count, "\(gone)")
        for middle in own { XCTAssertTrue(gone.contains { Self.apart($0, middle) < 2 }, "\(middle)") }
        XCTAssertTrue(drawn.contains { Self.apart($0, .init(-89.5, 65.6)) < 2 }, "the neighbour at the northern exit")
        XCTAssertGreaterThan(drawn.count, 20)
    }

    /// With nothing bought; with each line there bought, and both, in either
    /// order; with each station bought by itself.
    func testTheyStandOverTheLinesAndStations() throws {
        let highSpeed = RealBranchLine.taiwanHighSpeedRail, airport = "tymc:A"
        let base = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        _ = base.realRailwayTraces
        let heights = base.heights, railways = base.railways, models = Self.models()
        let baseLaying = base.realLineLaying
        let thsrLine = try XCTUnwrap(base.buyableRealLines.first { $0.id == highSpeed }, "\(highSpeed) on sale")
        let airportLine = try XCTUnwrap(base.buyableRealLines.first { $0.id == airport }, "\(airport) on sale")

        let results: [(name: String, stations: Int, airportLaid: Bool, alone: Bool, result: LineCheckResult)] = try Self.withCrew { crew in
            func checkJob(for world: GameWorld) -> Crew.Job<LineCheckResult> {
                crew.job { isCancelled in
                    try Self.measureLineCheck(world: world, heights: heights, railways: railways, models: models, isCancelled: isCancelled)
                }
            }

            // Lay out THSR and Airport in parallel on the shared base game while
            // running the "nothing" scene and the two station-alone purchases.
            let thsrOfferJob = crew.job { _ in baseLaying.offer(for: thsrLine) }
            let airportOfferJob = crew.job { _ in baseLaying.offer(for: airportLine) }
            let nothingCheckJob = checkJob(for: base.world)

            var aloneCheckJobs: [(name: String, airportLaid: Bool, job: Crew.Job<LineCheckResult>)] = []
            for (name, system) in [("桃園", "thsr_sched"), ("高鐵桃園站", "tymc")] {
                let session = base.copy().kept()
                session.selectTool(.network)
                session.setNetworkMode(.platform)
                let real = try BundledRealData.station(name, in: system)
                let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
                XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
                let boughtWorld = session.kept().world
                aloneCheckJobs.append(("\(system) alone", system == "tymc", checkJob(for: boughtWorld)))
            }

            // Airport finishes first: acquire it, then immediately overlap the
            // second THSR offer (on top of Airport) with the first THSR offer.
            let airportOffer = try airportOfferJob.get()
            XCTAssertNil(airportOffer.problem, "[\(airport)]: \(airport)")
            let airportSession = base.copy().kept()
            XCTAssertTrue(airportSession.acquireRealLine(airportOffer), "[\(airport)]: \(airport): \(airportSession.message?.text ?? "")")
            _ = airportSession.kept()
            let airportCheckJob = checkJob(for: airportSession.world)
            let thsrOnAirportLine = try XCTUnwrap(airportSession.buyableRealLines.first { $0.id == highSpeed }, "[\(airport), \(highSpeed)]: \(highSpeed) on sale")
            let airportLaying = airportSession.realLineLaying
            let airportThenThsrOfferJob = crew.job { _ in airportLaying.offer(for: thsrOnAirportLine) }

            // Wait for the first THSR offer, acquire it, and lay out Airport on top.
            let thsrOffer = try thsrOfferJob.get()
            XCTAssertNil(thsrOffer.problem, "[\(highSpeed)]: \(highSpeed)")
            let thsrSession = base.copy().kept()
            XCTAssertTrue(thsrSession.acquireRealLine(thsrOffer), "[\(highSpeed)]: \(highSpeed): \(thsrSession.message?.text ?? "")")
            _ = thsrSession.kept()
            let thsrCheckJob = checkJob(for: thsrSession.world)
            let airportOnThsrLine = try XCTUnwrap(thsrSession.buyableRealLines.first { $0.id == airport }, "[\(highSpeed), \(airport)]: \(airport) on sale")
            let thsrLaying = thsrSession.realLineLaying
            let thsrThenAirportOfferJob = crew.job { _ in thsrLaying.offer(for: airportOnThsrLine) }

            let bothOffer = try thsrThenAirportOfferJob.get()
            XCTAssertNil(bothOffer.problem, "[\(highSpeed), \(airport)]: \(airport)")
            let bothSession = Self.copy(thsrSession, from: base)
            XCTAssertTrue(bothSession.acquireRealLine(bothOffer), "[\(highSpeed), \(airport)]: \(airport): \(bothSession.message?.text ?? "")")
            let bothCheckJob = checkJob(for: bothSession.kept().world)

            let airportFirstOffer = try airportThenThsrOfferJob.get()
            XCTAssertNil(airportFirstOffer.problem, "[\(airport), \(highSpeed)]: \(highSpeed)")
            let airportFirstSession = Self.copy(airportSession, from: base)
            XCTAssertTrue(airportFirstSession.acquireRealLine(airportFirstOffer), "[\(airport), \(highSpeed)]: \(highSpeed): \(airportFirstSession.message?.text ?? "")")
            let airportFirstCheckJob = checkJob(for: airportFirstSession.kept().world)

            var ordered: [(name: String, stations: Int, airportLaid: Bool, alone: Bool, result: LineCheckResult)] = [
                ("nothing", 0, false, false, try nothingCheckJob.get()),
                ("Airport", 1, true, false, try airportCheckJob.get()),
                ("THSR", 1, false, false, try thsrCheckJob.get()),
                ("both", 2, true, false, try bothCheckJob.get()),
                ("both, the Airport first", 2, true, false, try airportFirstCheckJob.get()),
            ]
            for entry in aloneCheckJobs {
                ordered.append((entry.name, 1, entry.airportLaid, true, try entry.job.get()))
            }
            return ordered
        }

        for entry in results {
            try assertCheck(entry.result, entry.name, stations: entry.stations, airportLaid: entry.airportLaid, alone: entry.alone)
        }
    }

    private func assertCheck(_ result: LineCheckResult, _ name: String, stations: Int, airportLaid: Bool, alone: Bool = false) throws {
        XCTAssertTrue(result.hallBuilt, "\(name): \(Self.hall.id)")
        XCTAssertTrue(result.airportBuilt, "\(name): \(Self.airport.id)")
        for entry in result.intrusions {
            XCTAssertEqual(entry.intrusion, 0, accuracy: 0.05, "\(name): \(entry.landmarkID) in the trains' room")
        }
        // Measured: A18 loses 2.0 % over the line bought; the hall 5.8 % at
        // its own station bought alone (15 % and it would not stand).
        // The high-speed line is under the ground: nothing of the hall is
        // cut but where its station alone is bought, which is laid on the
        // ground.
        if !(alone && !airportLaid) { XCTAssertEqual(result.hallShare, 0, accuracy: 0.0001, name) }
        XCTAssertLessThan(result.hallShare, 0.08, name)
        XCTAssertLessThan(result.airportShare, airportLaid ? 0.03 : 0.0001, name)
        let railsModel = try XCTUnwrap(result.airportRailsModel, name)
        let railsDrawn = try XCTUnwrap(result.airportRailsDrawn, name)
        XCTAssertEqual(railsModel, 16.38)
        XCTAssertGreaterThan(railsDrawn, 9.5, name)
        XCTAssertLessThan(railsDrawn, 13, name)

        // The game's stations there are theirs, with no house or entrance of
        // their own in them, and no platform of the Airport MRT's.
        for station in result.stations {
            XCTAssertTrue(station.underLandmark, "\(name): \(station.name)")
            // The high-speed station bought alone is laid on the ground.
            XCTAssertEqual(station.laidPlatformCount, alone && !airportLaid ? 2 : 0, "\(name): \(station.name)")
        }
        XCTAssertEqual(result.stations.count, stations, name)
        XCTAssertFalse(result.hasHouseInPlan, "\(name): a station house in them")
        XCTAssertFalse(result.hasExitInPlan, "\(name): an entrance in them")
    }

    // MARK: -

    /// A new game begun `east` and `north` metres from the hall's middle.
    private nonisolated static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: hall.latitude + north / degree,
                                             longitudeDegrees: hall.longitude + east / (degree * cos(hall.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func apart(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { hypot(a.x - b.x, a.y - b.y) }

    private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }
}
