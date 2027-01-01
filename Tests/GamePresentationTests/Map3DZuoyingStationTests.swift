import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2235: Zuoying and Xinzuoying, the studio's model: as it was
/// passed; its feet in the ground and its floors out of it wherever the
/// game began; of the real buildings only its own not drawn again, and the
/// car park over its tracks; whole over the real tracks and over the lines
/// and stations bought there, whichever they are, with none of the game's
/// own buildings and platforms in it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DZuoyingStationTests: XCTestCase {
    private nonisolated static let landmark = Map3DZuoyingStation.registration
    /// The studio's 0, its floor and its rails, over the model's foot.
    private nonisolated static let floor: Float = 4
    private nonisolated static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// The two stations' OpenStreetMap outlines (ways 111991261 and
    /// 303296097, ODbL), metres east and north of the model's origin.
    private static let highSpeedOutline: [SIMD2<Float>] = [
        .init(78.739, 24.146), .init(90.065, 34.498), .init(108.983, 13.783), .init(43.960, -45.595), .init(-28.089, -111.390),
        .init(-30.603, -108.665), .init(-45.920, -91.875), .init(-32.480, -79.599), .init(-67.351, -41.415), .init(45.161, 60.918),
    ]
    private static let traOutline: [SIMD2<Float>] = [
        .init(15.183, 111.390), .init(17.748, 108.565), .init(22.119, 103.762), .init(32.275, 92.598), .init(26.048, 86.938),
        .init(47.643, 63.187), .init(45.161, 60.918), .init(-67.351, -41.415), .init(-70.408, -44.194), .init(-95.399, -16.718),
        .init(-102.160, -9.279), .init(-105.618, -5.476), .init(-108.983, -1.785), .init(-80.236, 24.368), .init(-86.741, 31.240),
        .init(-13.070, 98.191), .init(-6.709, 91.475),
    ]

    // MARK: - Shared immutable data, parallel builds, and teardown (decision 2538)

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
        let near: LandmarkMesh
        let far: LandmarkMesh
        let nearFloors: [SIMD3<Float>]
        let allFloors: [SIMD3<Float>]
        let nearFeet: [Map3DVertex]
        let allFeet: [Map3DVertex]
    }

    private struct BeginningResult: Sendable {
        let isBuilt: Bool
        let railsIsNil: Bool
        let sunk: Float
        let minAbove: Float
        let maxAbove: Float
        let share: Float
        let laid: Laid?
    }

    private struct StationCheck: Sendable {
        let name: String
        let underLandmark: Bool
        let hasLaidPlatforms: Bool
    }

    private struct LineCheckResult: Sendable {
        let isBuilt: Bool
        let centreDistance: Float
        let share: Float
        let intrusions: [(full: Bool, cut: Float, inRoom: Float)]
        let railsModel: Float?
        let railsDrawn: Float?
        let minAbove: Float?
        let maxAbove: Float?
        let placeGround: Float
        let footGrounds: [Float]
        let stations: [StationCheck]
        let hasHouseInPlan: Bool
        let hasExitInPlan: Bool
    }

    private static var cachedModelData: ModelData?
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
            cachedModelData = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func modelData() -> ModelData {
        if let cachedModelData { return cachedModelData }
        let near = landmark.model(full: true)
        let far = landmark.model(full: false)
        let nearFloors = floors(of: near)
        let farFloors = floors(of: far)
        let nearFeet = near.vertices.filter { $0.z < 0.01 }
        let allFeet = [near, far].flatMap { $0.vertices.filter { $0.z < 0.01 } }
        let data = ModelData(
            near: near,
            far: far,
            nearFloors: nearFloors,
            allFloors: nearFloors + farFloors,
            nearFeet: nearFeet,
            allFeet: allFeet
        )
        cachedModelData = data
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

    private static func withCrew<T>(_ body: @MainActor (Crew) throws -> T) throws -> T {
        let crew = Crew()
        activeCrew = crew
        defer {
            crew.end()
            if activeCrew === crew { activeCrew = nil }
        }
        return try body(crew)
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
        return Laid(snapshot: snapshot, frame: frame, builder: builder, built: built)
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
        let snapshot = laid.snapshot
        let frame = laid.frame
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - place.centre.x, place.centre.z - p.z) }

        var intrusions: [(full: Bool, cut: Float, inRoom: Float)] = []
        for (full, mesh) in [(true, models.near), (false, models.far)] {
            if isCancelled() { throw CancellationError() }
            let cut = place.room.intrusion(of: place.stood(mesh))
            let inRoom = place.room.intrusion(of: place.mesh(mesh))
            intrusions.append((full: full, cut: cut, inRoom: inRoom))
        }

        let minAbove: Float?
        let maxAbove: Float?
        if let rails = place.rails {
            let up = rails.drawn - floor
            var lo = Float.infinity
            var hi = -Float.infinity
            for spot in models.nearFloors {
                let value = place.ground + spot.z + up - builder.drawnGround(x: place.centre.x + spot.x, z: place.centre.z - spot.y)
                if value < lo { lo = value }
                if value > hi { hi = value }
            }
            minAbove = models.nearFloors.isEmpty ? nil : lo
            maxAbove = models.nearFloors.isEmpty ? nil : hi
        } else {
            minAbove = nil
            maxAbove = nil
        }
        let footGrounds = models.nearFeet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) }

        var stations: [StationCheck] = []
        for station in world.stations where !station.isDepot {
            let middles = snapshot.platforms.filter { $0.platform.station == station.id }
                .compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }
                .map { local($0.at($0.length / 2).point) }
            guard middles.contains(where: { hypot($0.x, $0.y) < 300 }) else { continue }
            stations.append(StationCheck(
                name: station.name,
                underLandmark: builder.state.stations.underStationLandmarks.contains(station.id),
                hasLaidPlatforms: builder.state.platforms.laidPlatforms.contains { $0.station == station.id }
            ))
        }
        let hasHouseInPlan = builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }
        let hasExitInPlan = builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }

        return LineCheckResult(
            isBuilt: laid.built.contains(landmark.id),
            centreDistance: hypot(place.centre.x, place.centre.z),
            share: place.share,
            intrusions: intrusions,
            railsModel: place.rails?.model,
            railsDrawn: place.rails?.drawn,
            minAbove: minAbove,
            maxAbove: maxAbove,
            placeGround: place.ground,
            footGrounds: footGrounds,
            stations: stations,
            hasHouseInPlan: hasHouseInPlan,
            hasExitInPlan: hasExitInPlan
        )
    }

    /// Every triangle kept, near and far in one box, a centimetre from
    /// where the studio measured it; only its upright panes are glass.
    func testTheModelIsTheStudios() throws {
        let landmark = Self.landmark
        let models = Self.modelData()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - landmark.latitude, $0.origin.longitude - landmark.longitude) < 0.005 },
                     "the study it replaces")
        for (full, triangles) in [(true, 9_412), (false, 3_848)] {
            let model = full ? models.near : models.far, name = full ? "near" : "far"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), name)
            // The foot's stone is the foot's alone, and the foot all stone.
            let stone = landmark.palette[0]
            XCTAssertEqual(stone, LandmarkMesh.plinthStone)
            XCTAssertTrue(model.vertices.allSatisfy { ($0.color == stone) ? $0.z < Self.floor + 0.02 : $0.z > Self.floor - 0.02 }, name)
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map { $0.z - Self.floor }
            for (found, wanted) in [(east.min(), -111.61), (east.max(), 145.61), (north.min(), -114.41), (north.max(), 160.01),
                                    (up.min(), -4), (up.max(), 31.45)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 }, name)
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with the real
    /// tracks drawn (its rails on theirs) and without: every foot of it
    /// goes on down into the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let models = Self.modelData()
        let feet = models.allFeet
        let floors = models.allFloors
        XCTAssertGreaterThan(floors.count, 5_000)
        let railways = try Self.railways()
        let heights = try Self.heights()

        let results: [(step: Int, withRailways: Bool, result: BeginningResult)] = try Self.withCrew { crew in
            var jobs: [(step: Int, withRailways: Bool, job: Crew.Job<BeginningResult>)] = []
            jobs.reserveCapacity(32)
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                let world = try Self.world(east: east, north: north)
                for withRailways in [true, false] {
                    let real: RealRailways? = withRailways ? railways : nil
                    let keepLaid = step == 0 && withRailways
                    let job = crew.job { isCancelled -> BeginningResult in
                        let laid = try Self.laid(world: world, heights: heights, railways: real, isCancelled: isCancelled)
                        if isCancelled() { throw CancellationError() }
                        var builder = laid.own
                        let place = builder.stationLandmarkPlace(Self.landmark, snapshot: laid.snapshot, frame: laid.frame)
                        let up = (place.rails?.drawn ?? Self.floor) - Self.floor
                        let sunk = feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min() ?? 0
                        var minAbove = Float.infinity
                        var maxAbove = -Float.infinity
                        for spot in floors {
                            let value = place.ground + spot.z + up - builder.drawnGround(x: place.centre.x + spot.x, z: place.centre.z - spot.y)
                            if value < minAbove { minAbove = value }
                            if value > maxAbove { maxAbove = value }
                        }
                        return BeginningResult(
                            isBuilt: laid.built.contains(Self.landmark.id),
                            railsIsNil: place.rails == nil,
                            sunk: sunk,
                            minAbove: minAbove,
                            maxAbove: maxAbove,
                            share: place.share,
                            laid: keepLaid ? laid : nil
                        )
                    }
                    jobs.append((step, withRailways, job))
                }
            }
            return try jobs.map { ($0.step, $0.withRailways, try $0.job.get()) }
        }

        var least = Float.infinity, over = -Float.infinity, shown = Float(0)
        for entry in results {
            let result = entry.result
            if let laid = result.laid { Self.cachedOriginLaid = laid }
            XCTAssertTrue(result.isBuilt)
            XCTAssertEqual(result.railsIsNil, !entry.withRailways)
            least = min(least, result.sunk)
            over = max(over, -result.minAbove)
            shown = max(shown, result.maxAbove)
            XCTAssertLessThan(result.share, 0.001)
        }
        // Measured: 3.00 m; 0.31 m; 2.99 m, platforms 1.31 m high with it.
        XCTAssertGreaterThan(least, 2.5, "in the air")
        XCTAssertLessThan(over, -0.2, "its floors under the ground")
        XCTAssertLessThan(shown, 3.3, "high over the ground")
    }

    /// Of the map's buildings only its own two are not drawn again, and the
    /// car park on a deck over the tracks at its south-western end (way
    /// 125062095), which the game draws as a block from the ground up, the
    /// trains running into it, until a line there is bought. None of the
    /// others is under anything of it; the only road that is, is its own
    /// taxi lane under the canopies.
    func testOnTheMap() throws {
        let landmark = Self.landmark
        let laid: Laid
        if let cached = Self.cachedOriginLaid {
            laid = cached
            Self.cachedOriginLaid = nil
        } else {
            laid = try Self.laid(world: try Self.world(east: 0, north: 0), heights: try Self.heights(), railways: try Self.railways(), isCancelled: { false })
        }
        var builder = laid.own
        let frame = laid.frame
        let place = builder.stationLandmarkPlace(landmark, snapshot: laid.snapshot, frame: frame)
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let models = Self.modelData()
        let points = Set([models.near, models.far].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - place.centre.x, place.centre.z - p.z) }

        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets: [(service: Bool, length: Float)] = []
        for road in map.groundRoads {
            var under = Float(0)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let length = Float(hypot(b.x - a.x, b.z - a.z)), steps = max(1, Int(length))
                for step in 0..<steps {
                    let t = Double(step) / Double(steps)
                    let at = Map3DPoint(Float(a.x + (b.x - a.x) * t), 0, Float(a.z + (b.z - a.z) * t))
                    if place.plan.covers(at) { under += length / Float(steps) }
                }
            }
            if under > 0 { streets.append((road.kind == .service, under)) }
        }
        XCTAssertTrue(streets.allSatisfy(\.service), "a street through it: \(streets)")
        XCTAssertLessThan(streets.reduce(0) { $0 + $1.length }, 140)

        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        builder.target = .near
        let placed = Self.triangles(builder)
        let tracks = builder.state.realTrains.realTrackLines.flatMap { $0.map(local) }
        XCTAssertFalse(tracks.isEmpty)
        var own: [String] = [], drawn = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { local(builder.point(x: $0.x, y: $0.y, height: 0)) }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 300, abs(middle.y) < 300 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) == placed else {
                drawn += 1
                XCTAssertFalse(points.contains { Self.inside($0, ring) }, "the building round \(middle) stands in it")
                continue
            }
            if Self.inside(middle, Self.highSpeedOutline) { own.append("high-speed") } else if Self.inside(middle, Self.traOutline) { own.append("TRA") } else {
                own.append("car park")
                XCTAssertLessThan(hypot(middle.x + 94.9, middle.y + 75.1), 5, "the building round \(middle) is gone")
                XCTAssertTrue(tracks.contains { Self.inside($0, ring) }, "no track under it")
            }
        }
        XCTAssertEqual(own.sorted(), ["TRA", "car park", "high-speed"])
        XCTAssertGreaterThan(drawn, 70)
    }

    /// With the real tracks drawn and nothing bought; with each line there
    /// bought, and all of them; with each station bought by itself.
    func testItStandsOverTheLinesAndStations() throws {
        let models = Self.modelData()
        let blank = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        _ = blank.realRailwayTraces
        let buyable = blank.buyableRealLines
        let heights = blank.heights
        let railways = blank.railways

        func line(_ id: String, in lines: [RealBranchLine], context: [String]) throws -> RealBranchLine {
            try XCTUnwrap(lines.first { $0.id == id }, "\(context): \(id) on sale")
        }

        let thsrLine = try line(RealBranchLine.taiwanHighSpeedRail, in: buyable, context: [RealBranchLine.taiwanHighSpeedRail])
        let pingtungLine = try line(RealBranchLine.pingtungLine, in: buyable, context: [RealBranchLine.pingtungLine])
        let redLine = try line("krtc:KR", in: buyable, context: ["krtc:KR"])

        let results: [(name: String, stations: Int, alone: Bool, result: LineCheckResult)] = try Self.withCrew { crew in
            func scheduleCheck(_ world: GameWorld) -> Crew.Job<LineCheckResult> {
                crew.job { isCancelled in
                    try Self.measureLineCheck(world: world, heights: heights, railways: railways, models: models, isCancelled: isCancelled)
                }
            }
            @MainActor func scheduleOffer(_ session: GameSession, _ real: RealBranchLine) -> Crew.Job<RealLineOffer> {
                let laying = session.realLineLaying
                return crew.job { isCancelled in
                    if isCancelled() { throw CancellationError() }
                    return laying.offer(for: real)
                }
            }

            // Start the three independent line offers (heaviest first) alongside
            // the untouched and lone-station scene checks.
            let thsrOfferJob = scheduleOffer(blank, thsrLine)
            let pingtungOfferJob = scheduleOffer(blank, pingtungLine)
            let redOfferJob = scheduleOffer(blank, redLine)
            let nothingCheckJob = scheduleCheck(blank.world)

            var loneCheckJobs: [(name: String, job: Crew.Job<LineCheckResult>)] = []
            for (name, system) in [("新左營", "tra_sched"), ("左營", "thsr_sched"), ("左營", "krtc")] {
                let session = blank.copy().kept()
                session.selectTool(.network)
                session.setNetworkMode(.platform)
                let real = try BundledRealData.station(name, in: system)
                let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
                XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
                _ = session.kept()
                loneCheckJobs.append(("\(system) alone", scheduleCheck(session.world)))
            }

            let redOffer = try redOfferJob.get()
            let redSession = blank.copy().kept()
            XCTAssertNil(redOffer.problem, "[\("krtc:KR")]: krtc:KR")
            XCTAssertTrue(redSession.acquireRealLine(redOffer), "[\("krtc:KR")]: krtc:KR: \(redSession.message?.text ?? "")")
            _ = redSession.kept()
            let redCheckJob = scheduleCheck(redSession.world)

            let pingtungOffer = try pingtungOfferJob.get()
            let pingtungSession = blank.copy().kept()
            XCTAssertNil(pingtungOffer.problem, "[\(RealBranchLine.pingtungLine)]: \(RealBranchLine.pingtungLine)")
            XCTAssertTrue(pingtungSession.acquireRealLine(pingtungOffer),
                          "[\(RealBranchLine.pingtungLine)]: \(RealBranchLine.pingtungLine): \(pingtungSession.message?.text ?? "")")
            _ = pingtungSession.kept()
            let pingtungCheckJob = scheduleCheck(pingtungSession.world)

            let thsrOffer = try thsrOfferJob.get()
            let thsrSession = blank.copy().kept()
            XCTAssertNil(thsrOffer.problem, "[\(RealBranchLine.taiwanHighSpeedRail)]: \(RealBranchLine.taiwanHighSpeedRail)")
            XCTAssertTrue(thsrSession.acquireRealLine(thsrOffer),
                          "[\(RealBranchLine.taiwanHighSpeedRail)]: \(RealBranchLine.taiwanHighSpeedRail): \(thsrSession.message?.text ?? "")")
            _ = thsrSession.kept()
            let thsrCheckJob = scheduleCheck(thsrSession.world)

            // "all" branches from THSR's already-acquired world (same first line).
            let allIDs = [RealBranchLine.taiwanHighSpeedRail, "krtc:KR", RealBranchLine.pingtungLine]
            let allSession = thsrSession.copy().kept()
            let allRedLine = try line("krtc:KR", in: allSession.buyableRealLines, context: allIDs)
            let allRedOffer = try scheduleOffer(allSession, allRedLine).get()
            XCTAssertNil(allRedOffer.problem, "\(allIDs): krtc:KR")
            XCTAssertTrue(allSession.acquireRealLine(allRedOffer), "\(allIDs): krtc:KR: \(allSession.message?.text ?? "")")
            _ = allSession.kept()
            let allPingtungLine = try line(RealBranchLine.pingtungLine, in: allSession.buyableRealLines, context: allIDs)
            let allPingtungOffer = try scheduleOffer(allSession, allPingtungLine).get()
            XCTAssertNil(allPingtungOffer.problem, "\(allIDs): \(RealBranchLine.pingtungLine)")
            XCTAssertTrue(allSession.acquireRealLine(allPingtungOffer), "\(allIDs): \(RealBranchLine.pingtungLine): \(allSession.message?.text ?? "")")
            _ = allSession.kept()
            let allCheckJob = scheduleCheck(allSession.world)

            var ordered: [(name: String, stations: Int, alone: Bool, result: LineCheckResult)] = [
                ("nothing", 0, false, try nothingCheckJob.get()),
                ("Pingtung", 1, false, try pingtungCheckJob.get()),
                ("Red", 1, false, try redCheckJob.get()),
                ("THSR", 1, false, try thsrCheckJob.get()),
                ("all", 2, false, try allCheckJob.get()),
            ]
            for (name, job) in loneCheckJobs {
                ordered.append((name, 1, true, try job.get()))
            }
            return ordered
        }

        for entry in results {
            try assertLineCheck(entry.result, entry.name, stations: entry.stations, alone: entry.alone)
        }
    }

    private func assertLineCheck(_ result: LineCheckResult, _ name: String, stations: Int, alone: Bool = false) throws {
        XCTAssertTrue(result.isBuilt, name)
        XCTAssertLessThan(result.centreDistance, 0.05, "\(name): moved")

        // Measured: none of it is cut over the lines; at a station bought
        // by itself up to 0.44 % of it (15 % and it would not stand).
        XCTAssertLessThan(result.share, 0.01, name)
        for intrusion in result.intrusions {
            if !alone { XCTAssertEqual(intrusion.cut, 0, accuracy: 0.01, "\(name): cut") }
            XCTAssertEqual(intrusion.inRoom, 0, accuracy: 0.05, "\(name): in the trains' room")
        }

        // Its rails 4.6 to 5.6 m over the model's foot, so its floors over
        // the ground everywhere and its feet all the way down into it.
        let railsModel = try XCTUnwrap(result.railsModel, name)
        let railsDrawn = try XCTUnwrap(result.railsDrawn, name)
        XCTAssertEqual(railsModel, Self.floor)
        XCTAssertGreaterThan(railsDrawn, 4.5, name)
        XCTAssertLessThan(railsDrawn, 5.7, name)
        XCTAssertGreaterThan(try XCTUnwrap(result.minAbove), 0.5, "\(name): the ground over its floors")
        XCTAssertLessThan(try XCTUnwrap(result.maxAbove), 4, "\(name): its floors high over the ground")
        for drawn in result.footGrounds {
            XCTAssertLessThan(result.placeGround, drawn - 1, "\(name): in the air")
        }

        // The game's stations there are its, with no house, platform or
        // entrance of their own.
        for station in result.stations {
            XCTAssertTrue(station.underLandmark, "\(name): \(station.name)")
            XCTAssertFalse(station.hasLaidPlatforms, "\(name): \(station.name)'s platforms")
        }
        XCTAssertEqual(result.stations.count, stations, name)
        XCTAssertFalse(result.hasHouseInPlan, "\(name): a station house in it")
        XCTAssertFalse(result.hasExitInPlan, "\(name): an entrance in it")
    }

    // MARK: -

    /// A new game begun `east` and `north` metres from it.
    private nonisolated static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    /// Spots a metre apart on the lowest level faces of `model` from its
    /// floor to its platforms' tops.
    private nonisolated static func floors(of model: LandmarkMesh) -> [SIMD3<Float>] {
        var lowest: [SIMD2<Int32>: Float] = [:]
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard t.allSatisfy({ $0.nz > 0.99 && $0.z > floor - 0.01 && $0.z < floor + 1.4 }) else { continue }
            let (a, b, c) = (t[0], t[1], t[2]), area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            guard abs(area) > 1e-4 else { continue }
            let xs = t.map(\.x), ys = t.map(\.y)
            for i in stride(from: Int32(xs.min()!.rounded(.up)), through: Int32(xs.max()!.rounded(.down)), by: 1) {
                for j in stride(from: Int32(ys.min()!.rounded(.up)), through: Int32(ys.max()!.rounded(.down)), by: 1) {
                    let x = Float(i), y = Float(j)
                    let v = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area, w = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
                    guard v >= 0, w >= 0, v + w <= 1 else { continue }
                    lowest[SIMD2(i, j)] = min(lowest[SIMD2(i, j)] ?? .infinity, a.z + (b.z - a.z) * v + (c.z - a.z) * w)
                }
            }
        }
        return lowest.map { SIMD3(Float($0.key.x), Float($0.key.y), $0.value) }
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }
}
