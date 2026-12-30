import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2244: Taichung's high-speed station, Xinwuri and the MRT's
/// terminus, the studio's model in two: as it was passed; its feet in the
/// ground wherever the game began; of the real buildings only its own not
/// drawn again; the high-speed hall on the High Speed Rail's drawn rails and
/// the rest on the ground, whichever lines and stations are bought there,
/// with none of the game's own buildings and platforms in either.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DTaichungHSRStationTests: XCTestCase {
    private static let landmark = Map3DTaichungHSRStation.registration
    private static let grounds = Map3DTaichungHSRStation.grounds
    /// The studio's 0 over the model's foot.
    private static let raise: Float = 1.6

    // MARK: - Read-only shared origin scene and fixtures (decision 2467)

    private struct OriginScene {
        let world: GameWorld
        let frame: RealWorldFrame
        let snapshot: RailwaySnapshot
        let builder: Map3DScene.Builder
        let built: Set<String>
    }

    private static var sharedOrigin: OriginScene?
    private static var sharedFootprints: FootprintTiles?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedOrigin = nil
            sharedFootprints = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func originScene() throws -> OriginScene {
        if let sharedOrigin { return sharedOrigin }
        let world = try world(east: 0, north: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let (builder, built) = try buildScene(round: landmark, world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                              railways: try BundledRealData.railways(), snapshot: snapshot, frame: frame)
        let made = OriginScene(world: world, frame: frame, snapshot: snapshot, builder: builder, built: built)
        sharedOrigin = made
        return made
    }

    private static func footprints() throws -> FootprintTiles {
        if let sharedFootprints { return sharedFootprints }
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let loaded = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        sharedFootprints = loaded
        return loaded
    }

    /// Every triangle kept but twelve bars and posts of the far one, near
    /// and far in one box, a centimetre from where the studio measured it;
    /// only the grey-green windows are glass.
    func testTheModelIsTheStudios() throws {
        XCTAssertNil(Map3DExteriorStudy.allCases.first {
            hypot($0.origin.latitude - Self.landmark.latitude, $0.origin.longitude - Self.landmark.longitude) < 0.005
        }, "the study it replaces")
        XCTAssertEqual([Self.landmark.latitude, Self.landmark.longitude], [Self.grounds.latitude, Self.grounds.longitude])
        for (full, triangles) in [(true, 9_444), (false, 3_828)] {
            let name = full ? "near" : "far"
            XCTAssertEqual([Self.landmark, Self.grounds].reduce(0) { $0 + $1.model(full: full).indices.count / 3 }, triangles, name)
            for (unit, east, north, top) in [(Self.landmark, (24.11, 167.56), (-172.19, 252.93), 30.95),
                                             (Self.grounds, (-323.02, 76.00), (-227.13, -70.00), 24.46)] as [(Map3DLandmarkRegistration, (Float, Float), (Float, Float), Float)] {
                XCTAssertEqual(Map3DLandmarkRegistry.registration(unit.id)?.map, "taiwan")
                let model = unit.model(full: full)
                let x = model.vertices.map(\.x), y = model.vertices.map(\.y), up = model.vertices.map { $0.z - Self.raise }
                for (found, wanted) in [(x.min(), east.0), (x.max(), east.1), (y.min(), north.0), (y.max(), north.1),
                                        (up.min(), -Self.raise), (up.max(), top)] as [(Float?, Float)] {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, "\(unit.id) \(name)")
                }
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
                XCTAssertFalse(glass.isEmpty, "\(unit.id) \(name)")
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.patinaGreen }, "\(unit.id) \(name)")
            }
        }
    }

    /// The High Speed Rail's shape has no point for kilometres either side
    /// of the station: its track and trains are laid there all the same.
    func testTheHighSpeedLineRunsThroughTheStation() throws {
        let origin = try Self.originScene()
        let at = origin.frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let middle = origin.builder.point(x: at.x, y: at.y, height: 0)
        // Along the platforms, 100 m east of the origin and 40 m north.
        let near = origin.builder.state.realTrains.realTrackLines.filter { line in
            line.contains { abs($0.x - middle.x - 120) < 40 && abs(middle.z - $0.z - 40) < 30 }
        }
        XCTAssertFalse(near.isEmpty, "no high-speed track at the station")
        // Through the whole scene, whichever track each piece of it is of.
        let north = near.joined().map { middle.z - $0.z }
        XCTAssertLessThan(try XCTUnwrap(north.min()), -400)
        XCTAssertGreaterThan(try XCTUnwrap(north.max()), 400)
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart: every foot of it
    /// goes on down into the ground, and what stands on the ground is not
    /// under it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        struct StepReport: Sendable {
            let builtAll: Bool
            let least: Float
            let most: Float
            let share: Float
        }
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let units = [Self.landmark, Self.grounds]
        let origin = try Self.originScene()
        let first = Self.measureStep(units: units, builder: origin.builder, built: origin.built, snapshot: origin.snapshot, frame: origin.frame)
        let rest = try Self.parallel(15) { offset -> StepReport in
            let step = offset + 1
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            // `landmark` and `grounds` share identical coordinates, so one scene
            // build covers both (value-copied per unit below).
            let (builder, built) = try Self.buildScene(round: units[0], world: world, heights: heights, railways: railways,
                                                       snapshot: snapshot, frame: frame)
            let m = Self.measureStep(units: units, builder: builder, built: built, snapshot: snapshot, frame: frame)
            return StepReport(builtAll: m.builtAll, least: m.least, most: m.most, share: m.share)
        }
        var least = first.least, most = first.most, share = first.share
        XCTAssertTrue(first.builtAll)
        for report in rest {
            XCTAssertTrue(report.builtAll)
            least = min(least, report.least)
            most = max(most, report.most)
            share = max(share, report.share)
        }
        // Measured: 2.42 to 4.10 m of ground over the feet, the lowest
        // floor 4.0 m over them; 7.9 % cut (15 % and it would not stand).
        XCTAssertGreaterThan(least, 2, "in the air")
        XCTAssertLessThan(most, 4.2, "its floors under the ground")
        XCTAssertLessThan(share, 0.1)
    }

    /// Of the map's buildings only its own are not drawn again, and none of
    /// the others stands in it; no road runs through a wall of it on the
    /// ground but those that pass under its raised floors.
    func testOnTheMap() throws {
        let origin = try Self.originScene()
        var builder = origin.builder
        let frame = origin.frame
        let place = builder.stationLandmarkPlace(Self.landmark, snapshot: origin.snapshot, frame: frame)
        let points = Set([Self.landmark, Self.grounds].flatMap { [$0.model(full: true), $0.model(full: false)] }.flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
        let footprints = try Self.footprints()
        builder.target = .near
        let placed = Self.triangles(builder)
        var own: [SIMD2<Float>] = [], drawn = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { corner -> SIMD2<Float> in
                let p = builder.point(x: corner.x, y: corner.y, height: 0)
                return SIMD2(p.x - place.centre.x, place.centre.z - p.z)
            }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 400, abs(middle.y) < 400 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) == placed else {
                drawn += 1
                var low = ring[0], high = ring[0]
                for p in ring.dropFirst() { low = pointwiseMin(low, p); high = pointwiseMax(high, p) }
                XCTAssertFalse(points.contains { $0.x >= low.x && $0.x <= high.x && $0.y >= low.y && $0.y <= high.y && Self.inside($0, ring) },
                               "the building round \(middle) stands in it")
                continue
            }
            own.append(middle)
        }
        // The high-speed hall and a hut under its northern end, the halls on
        // the ground, two platform roofs and two covered ways.
        XCTAssertEqual(own.count, 7, "\(own)")
        XCTAssertGreaterThan(drawn, 10)
    }

    /// With the real tracks drawn and nothing bought; with each line there
    /// bought, and both; with each station bought by itself.
    func testItStandsOverTheLinesAndStations() throws {
        let base = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        let green = base.copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: green)
        _ = green.kept()
        let thsr = base.copy()
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: thsr)
        _ = thsr.kept()
        let both = thsr.copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: both)
        _ = both.kept()
        var cases: [(name: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?, stations: Int)] = [
            ("nothing", base.world, base.heights, base.railways, 0),
            ("Green", green.world, green.heights, green.railways, 1),
            ("THSR", thsr.world, thsr.heights, thsr.railways, 1),
            ("both", both.world, both.heights, both.railways, 2),
        ]
        for (name, system) in [("新烏日", "tra_sched"), ("台中", "thsr_sched")] {
            let session = base.copy()
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(name, in: system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
            _ = session.kept()
            cases.append(("\(system) alone", session.world, session.heights, session.railways, 1))
        }
        let units = [Self.landmark, Self.grounds], scenarios = cases
        let reports = try Self.parallel(scenarios.count) { index in
            let item = scenarios[index]
            return try Self.inspectScenario(item.name, world: item.world, heights: item.heights, railways: item.railways,
                                            expectedStations: item.stations, units: units)
        }
        for report in reports { assertScenario(report) }
    }

    private struct UnitReport: Sendable {
        let id: String
        let what: String
        let built: Bool
        let moved: Float
        let share: Float
        let intrusions: [Float]
        let railsDrawn: Float?
        let railsRatio: Float?
        let sink: Float
    }

    private struct ScenarioReport: Sendable {
        let name: String
        let expectedStations: Int
        let units: [UnitReport]
        let foundStations: Int
        let stationChecks: [(name: String, underLandmark: Bool, laidPlatforms: Bool)]
        let houseInPlan: Bool
        let exitInPlan: Bool
    }

    private func assertScenario(_ report: ScenarioReport) {
        for unit in report.units {
            XCTAssertTrue(unit.built, unit.what)
            XCTAssertLessThan(unit.moved, 0.05, "\(unit.what) moved")
            // Measured: up to 9.1 % (the MRT bought by itself, its trains
            // through the concourse); 15 % and it would not stand.
            XCTAssertLessThan(unit.share, 0.12, unit.what)
            for intrusion in unit.intrusions {
                XCTAssertEqual(intrusion, 0, accuracy: 0.05, "\(unit.what) in the trains' room")
            }
            // The hall on the High Speed Rail's rails at the real ones'
            // height, 18.4 m over the ground (decision 2254), not the MRT's:
            // neither pressed nor stretched; the rest as it was built.
            if unit.id == Self.landmark.id {
                let drawn = unit.railsDrawn, ratio = unit.railsRatio
                XCTAssertNotNil(drawn, unit.what)
                if let drawn, let ratio {
                    XCTAssertEqual(drawn - unit.sink, 18.4, accuracy: 0.1, unit.what)
                    XCTAssertEqual(ratio, 1, accuracy: 0.01, unit.what)
                }
            } else {
                XCTAssertNil(unit.railsDrawn, unit.what)
            }
        }
        for station in report.stationChecks {
            XCTAssertTrue(station.underLandmark, "\(report.name): \(station.name)")
            XCTAssertFalse(station.laidPlatforms, "\(report.name): \(station.name)'s platforms")
        }
        XCTAssertEqual(report.foundStations, report.expectedStations, report.name)
        XCTAssertFalse(report.houseInPlan, "\(report.name): a station house in it")
        XCTAssertFalse(report.exitInPlan, "\(report.name): an entrance in it")
    }

    nonisolated private static func inspectScenario(
        _ name: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        expectedStations: Int, units: [Map3DLandmarkRegistration]
    ) throws -> ScenarioReport {
        let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, built) = try Self.buildScene(round: units[0], world: world, heights: heights, railways: railways,
                                                   snapshot: snapshot, frame: frame)
        var plans: [LandmarkPlan] = [], centre = Map3DPoint.zero, unitReports: [UnitReport] = []
        for unit in units {
            let place = builder.stationLandmarkPlace(unit, snapshot: snapshot, frame: frame), what = "\(name): \(unit.id)"
            let intrusions = [true, false].map { place.room.intrusion(of: place.mesh(unit.model(full: $0))) }
            unitReports.append(UnitReport(
                id: unit.id, what: what, built: built.contains(unit.id), moved: hypot(place.centre.x, place.centre.z),
                share: place.share, intrusions: intrusions, railsDrawn: place.rails?.drawn,
                railsRatio: place.rails.map { $0.drawn / $0.model }, sink: unit.sink
            ))
            plans.append(place.plan)
            centre = place.centre
        }
        // The game's stations there are its, with no house, platform or
        // entrance of their own.
        var stationChecks: [(String, Bool, Bool)] = []
        for station in world.stations where !station.isDepot {
            let middles = snapshot.platforms.filter { $0.platform.station == station.id }
                .compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }.map { $0.at($0.length / 2).point }
            guard middles.contains(where: { hypot($0.x - centre.x, $0.z - centre.z) < 400 }) else { continue }
            stationChecks.append((
                station.name,
                builder.state.stations.underStationLandmarks.contains(station.id),
                builder.state.platforms.laidPlatforms.contains { $0.station == station.id }
            ))
        }
        let houseInPlan = plans.contains { plan in builder.state.stations.houseFootprints.contains { $0.contains(where: plan.covers) } }
        let exitInPlan = plans.contains { plan in builder.state.underground.exits.values.joined().contains { plan.covers($0.point) } }
        return ScenarioReport(
            name: name, expectedStations: expectedStations, units: unitReports, foundStations: stationChecks.count,
            stationChecks: stationChecks, houseInPlan: houseInPlan, exitInPlan: exitInPlan
        )
    }

    nonisolated private static func measureStep(
        units: [Map3DLandmarkRegistration], builder: Map3DScene.Builder, built: Set<String>,
        snapshot: RailwaySnapshot, frame: RealWorldFrame
    ) -> (builtAll: Bool, least: Float, most: Float, share: Float) {
        var builtAll = true, least = Float.infinity, most = -Float.infinity, share = Float(0)
        for unit in units {
            var probe = builder
            if !built.contains(unit.id) { builtAll = false }
            let place = probe.stationLandmarkPlace(unit, snapshot: snapshot, frame: frame)
            share = max(share, place.share)
            for full in [true, false] {
                for foot in unit.model(full: full).vertices where foot.z < 0.01 {
                    let over = probe.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - place.ground
                    least = min(least, over)
                    most = max(most, over)
                }
            }
        }
        return (builtAll, least, most, share)
    }

    // MARK: -

    /// Exact nonisolated copy of ``Map3DStationLandmarksTests/built(round:world:heights:railways:reach:)``.
    nonisolated private static func buildScene(
        round landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        snapshot: RailwaySnapshot, frame: RealWorldFrame, reach: Double = 500
    ) throws -> (builder: Map3DScene.Builder, built: Set<String>) {
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let span = reach * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: place.x - span, minY: place.y - span, maxX: place.x + span, maxY: place.y + span)
        var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world, heights: heights)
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

    /// A new game begun `east` and `north` metres from it.
    nonisolated private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let origin = Map3DTaichungHSRStation.registration
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: origin.latitude + north / degree,
                                             longitudeDegrees: origin.longitude + east / (degree * cos(origin.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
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
