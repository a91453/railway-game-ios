import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2273: high-speed Tainan and Shalun, the studio's models: as they
/// were passed; their feet in the ground and its floors out of it wherever the
/// game began; of the real buildings only its own not drawn again, and no
/// street through anything of it lower than a lorry; whole over the real
/// tracks and over the lines and stations bought there, whichever they are,
/// with none of the game's own buildings and platforms in it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DTainanHSRStationTests: XCTestCase {
    private static let hall = Map3DTainanHSRStation.registration, shalun = Map3DTainanHSRStation.shalun
    private static let both = [hall, shalun]
    /// The studio's 0, the street, over the model's foot.
    private static let floor: Float = 1.2
    /// The middles of the stations' own buildings on the map, metres east
    /// and north of the hall's origin: its two platforms, the hall, the bus
    /// shelters north and south of it, and Shalun.
    private static let own: [SIMD2<Float>] = [.init(25.4, 30.0), .init(-4.3, 24.2), .init(-51.3, -12.3), .init(-100.6, 53.2), .init(-45.5, -66.2),
                                              .init(15.2, -104.9)]

    // MARK: - Read-only shared origin scene and map tiles (decision 2472)

    private struct OriginScene: @unchecked Sendable {
        let world: GameWorld
        let frame: RealWorldFrame
        let snapshot: RailwaySnapshot
        let builder: Map3DScene.Builder
        let built: Set<String>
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
        let (builder, built) = try buildScene(round: hall, world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                              railways: try BundledRealData.railways(), snapshot: snapshot, frame: frame)
        let made = OriginScene(world: world, frame: frame, snapshot: snapshot, builder: builder, built: built)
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

    /// Every triangle the studio passed is in one of the two, near and far
    /// in one box, a centimetre from where it was measured; only its
    /// upright panes are glass.
    func testTheModelIsTheStudios() throws {
        XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - Self.hall.latitude, $0.origin.longitude - Self.hall.longitude) < 0.005 },
                     "the study it replaces")
        let boxes: [(Map3DLandmarkRegistration, near: Int, far: Int, box: [Float], farTop: Float)] = [
            (Self.hall, 7_836, 3_304, [-117.15, 97.66, -133.57, 190.11, 0, 22.34], 22.34),
            (Self.shalun, 1_592, 664, [-45.23, 45.23, -78.12, 78.13, 0, 19.26], 19.26),
        ]
        XCTAssertEqual(boxes.map(\.near).reduce(0, +), 9_428)
        XCTAssertEqual(boxes.map(\.far).reduce(0, +), 3_968)
        for (landmark, near, far, box, farTop) in boxes {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? near : far, name)
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: landmark.palette), name)
                XCTAssertTrue(model.vertices.allSatisfy { $0.z > Self.floor - 0.02 || $0.color == Map3DPalette.concrete }, "\(name): its feet")
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                let found = [east.min(), east.max(), north.min(), north.max(), up.min(), up.max()]
                for (found, wanted) in zip(found, box.dropLast() + [full ? box[5] : farTop]) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
                }
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
                XCTAssertFalse(glass.isEmpty, name)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 }, name)
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with the real
    /// tracks drawn and without: every foot of both goes on down into the
    /// ground, and the hall's sill is out of it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let both = Self.both, hall = Self.hall, feetByLandmark = both.map(Self.feet(of:))
        let origin = try Self.originScene()

        var step0RailBuilder = origin.builder
        let step0RailChecks = try Self.measureBeginning(both: both, hallID: hall.id, feet: feetByLandmark,
                                                        builder: &step0RailBuilder, built: origin.built,
                                                        snapshot: origin.snapshot, frame: origin.frame, withRailways: true)

        let restChecks = try Self.parallel(16) { index -> [LandmarkCheck] in
            if index == 0 {
                var (builder, built) = try Self.buildScene(round: hall, world: origin.world, heights: heights, railways: nil,
                                                           snapshot: origin.snapshot, frame: origin.frame)
                return try Self.measureBeginning(both: both, hallID: hall.id, feet: feetByLandmark,
                                                 builder: &builder, built: built,
                                                 snapshot: origin.snapshot, frame: origin.frame, withRailways: false)
            }
            let step = index
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            var out: [LandmarkCheck] = []
            for real in [railways, nil] as [RealRailways?] {
                var (builder, built) = try Self.buildScene(round: hall, world: world, heights: heights, railways: real,
                                                           snapshot: snapshot, frame: frame)
                out.append(contentsOf: try Self.measureBeginning(both: both, hallID: hall.id, feet: feetByLandmark,
                                                                 builder: &builder, built: built,
                                                                 snapshot: snapshot, frame: frame, withRailways: real != nil))
            }
            return out
        }

        var least = Float.infinity, most = -Float.infinity
        for check in step0RailChecks + restChecks.joined() {
            XCTAssertTrue(check.built, check.id)
            if let expected = check.expectedRails {
                XCTAssertEqual(try XCTUnwrap(check.railsDrawn, check.id), expected, accuracy: 0.02, check.id)
            }
            XCTAssertGreaterThan(check.sunkCount, 80, check.id)
            least = min(least, check.least)
            most = max(most, check.most)
        }
        XCTAssertGreaterThan(least, 0.5, "in the air")
        XCTAssertLessThan(most, 1.6, "the ground over the hall's sill, 0.4 m over the street")
    }

    /// Of the map's buildings only its own are not drawn again. None of the
    /// others is under anything of it; and the streets that run under its
    /// upper floor have no part of it lower than 4.5 m over them.
    func testOnTheMap() throws {
        let origin = try Self.originScene()
        var builder = origin.builder
        let frame = origin.frame, snapshot = origin.snapshot
        let place = builder.stationLandmarkPlace(Self.hall, snapshot: snapshot, frame: frame)
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - place.centre.x, place.centre.z - p.z) }

        let tiles = try Self.baseMapTiles()
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var under = 0
        let stood = Self.both.flatMap { landmark in
            let p = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            return [true, false].map { p.stood(landmark.model(full: $0)) }
        }
        let indexed = stood.map(Map3DWuriStationsTests.IndexedMesh.init)
        let points = Array(Set(stood.flatMap(\.vertices).map { local($0.position) }))
        for road in map.groundRoads {
            var low: [SIMD2<Float>] = []
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                    let loc = local(at)
                    guard abs(loc.x) < 120, abs(loc.y) < 200 else { continue }
                    var lowest: Float?
                    for mesh in indexed {
                        if let y = mesh.lowest(over: at) { lowest = min(lowest ?? .infinity, y) }
                    }
                    guard let lowest else { continue }
                    under += 1
                    if lowest - builder.drawnGround(x: at.x, z: at.z) < 4.5 { low.append(loc) }
                }
            }
            if road.kind != .service { XCTAssertTrue(low.isEmpty, "a street through it: \(road.kind) \(low)") }
        }
        XCTAssertGreaterThan(under, 20)

        let footprints = try Self.footprintTiles()
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], drawn = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { local(builder.point(x: $0.x, y: $0.y, height: 0)) }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 300, abs(middle.y) < 350 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) == placed else {
                drawn += 1
                var low = ring[0], high = ring[0]
                for p in ring.dropFirst() { low = pointwiseMin(low, p); high = pointwiseMax(high, p) }
                XCTAssertFalse(points.contains { $0.x >= low.x && $0.x <= high.x && $0.y >= low.y && $0.y <= high.y && Map3DWuriStationsTests.inside($0, ring) },
                               "the building round \(middle) stands in it")
                continue
            }
            gone.append(middle)
        }
        XCTAssertEqual(gone.count, Self.own.count, "\(gone)")
        for middle in Self.own { XCTAssertTrue(gone.contains { hypot($0.x - middle.x, $0.y - middle.y) < 2 }, "\(middle)") }
        XCTAssertGreaterThan(drawn, 5)
    }

    /// With the real tracks drawn and nothing bought; with each line there
    /// bought, both, in either order; with each station bought by itself.
    /// Each stands on its own line's rails: the hall on the high-speed
    /// line's, and Shalun on the rails drawn there, 10.05 m over its foot
    /// before its line is bought and 12.05 m on the game's own viaduct. The
    /// line bought ends at Shalun's platforms (``RealBranchLine/bufferStop(system:network:name:)``)
    /// and goes through neither.
    func testItStandsOverTheLinesAndStations() throws {
        struct Scenario: Sendable {
            let name: String
            let world: GameWorld
            let heights: HeightGrid?
            let railways: RealRailways?
            let stations: Int
            let shalunRails: Float
        }

        let highSpeed = RealBranchLine.taiwanHighSpeedRail, shalun = "tra:SHALUN"
        let base = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()

        let shalunOnly = base.copy()
        _ = try SharedStationLayoutTests.buy([shalun], on: shalunOnly)
        _ = shalunOnly.kept()

        let thsrOnly = base.copy()
        _ = try SharedStationLayoutTests.buy([highSpeed], on: thsrOnly)
        _ = thsrOnly.kept()

        let thsrThenShalun = thsrOnly.copy()
        _ = try SharedStationLayoutTests.buy([shalun], on: thsrThenShalun)
        _ = thsrThenShalun.kept()

        let shalunThenThsr = shalunOnly.copy()
        _ = try SharedStationLayoutTests.buy([highSpeed], on: shalunThenThsr)
        _ = shalunThenThsr.kept()

        var scenarios: [Scenario] = [
            Scenario(name: "nothing", world: base.world, heights: base.heights, railways: base.railways, stations: 0, shalunRails: 10.05),
            Scenario(name: "Shalun", world: shalunOnly.world, heights: shalunOnly.heights, railways: shalunOnly.railways, stations: 1, shalunRails: 12.05),
            Scenario(name: "THSR", world: thsrOnly.world, heights: thsrOnly.heights, railways: thsrOnly.railways, stations: 1, shalunRails: 10.05),
            Scenario(name: "both", world: thsrThenShalun.world, heights: thsrThenShalun.heights, railways: thsrThenShalun.railways, stations: 2, shalunRails: 12.05),
            Scenario(name: "both, Shalun first", world: shalunThenThsr.world, heights: shalunThenThsr.heights, railways: shalunThenThsr.railways, stations: 2, shalunRails: 12.05),
        ]
        for (name, system, rails) in [("沙崙", "tra_sched", 12.05), ("台南", "thsr_sched", 10.05)] as [(String, String, Float)] {
            let session = base.copy()
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(name, in: system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
            _ = session.kept()
            scenarios.append(Scenario(name: "\(name) alone", world: session.world, heights: session.heights, railways: session.railways,
                                      stations: 1, shalunRails: rails))
        }

        let both = Self.both, hall = Self.hall, feetByLandmark = both.map(Self.feet(of:))
        let list = scenarios
        let reports = try Self.parallel(list.count) { index in
            let item = list[index]
            return try Self.inspectScenario(item.name, world: item.world, heights: item.heights, railways: item.railways,
                                            expectedStations: item.stations, shalunRails: item.shalunRails,
                                            both: both, hall: hall, feet: feetByLandmark)
        }
        for report in reports { try assertScenario(report) }
    }

    // MARK: -

    private struct UnitReport: Sendable {
        let name: String
        let isHall: Bool
        let built: Bool
        let moved: Float
        let railsDrawn: Float?
        let expectedRails: Float
        let share: Float
        let shareLimit: Float
        let intrusions: [Float]
        let leastFootBuried: Float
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

    private func assertScenario(_ report: ScenarioReport) throws {
        for unit in report.units {
            XCTAssertTrue(unit.built, unit.name)
            XCTAssertLessThan(unit.moved, 0.05, "\(unit.name): moved")
            XCTAssertEqual(try XCTUnwrap(unit.railsDrawn, unit.name), unit.expectedRails, accuracy: 0.02, "\(unit.name): its rails")
            XCTAssertLessThan(unit.share, unit.shareLimit, "\(unit.name): cut away for the trains")
            for intrusion in unit.intrusions {
                XCTAssertEqual(intrusion, 0, accuracy: 0.05, "\(unit.name): in the trains' room")
            }
            XCTAssertGreaterThan(unit.leastFootBuried, 0.5, "\(unit.name): in the air")
        }
        for station in report.stationChecks {
            XCTAssertTrue(station.underLandmark, "\(report.name): \(station.name)")
            XCTAssertFalse(station.laidPlatforms, "\(report.name): \(station.name)'s platforms")
        }
        XCTAssertEqual(report.foundStations, report.expectedStations, report.name)
        XCTAssertFalse(report.houseInPlan, "\(report.name): a station house in it")
        XCTAssertFalse(report.exitInPlan, "\(report.name): an entrance in it")
    }

    private struct LandmarkCheck: Sendable {
        let id: String
        let built: Bool
        let railsDrawn: Float?
        let expectedRails: Float?
        let sunkCount: Int
        let least: Float
        let most: Float
    }

    nonisolated private static func measureBeginning(
        both: [Map3DLandmarkRegistration], hallID: String, feet: [[Map3DVertex]],
        builder: inout Map3DScene.Builder, built: Set<String>, snapshot: RailwaySnapshot, frame: RealWorldFrame, withRailways: Bool
    ) throws -> [LandmarkCheck] {
        both.enumerated().map { index, landmark in
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            let expected: Float? = withRailways ? (landmark.id == hallID ? 13.7 : 10.05) : nil
            let sunk = feet[index].map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }
            return LandmarkCheck(id: landmark.id, built: built.contains(landmark.id), railsDrawn: place.rails?.drawn,
                                 expectedRails: expected, sunkCount: sunk.count,
                                 least: sunk.min() ?? .infinity, most: sunk.max() ?? -.infinity)
        }
    }

    nonisolated private static func inspectScenario(
        _ name: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        expectedStations: Int, shalunRails: Float,
        both: [Map3DLandmarkRegistration], hall: Map3DLandmarkRegistration, feet: [[Map3DVertex]]
    ) throws -> ScenarioReport {
        let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, built) = try Self.buildScene(round: hall, world: world, heights: heights, railways: railways,
                                                   snapshot: snapshot, frame: frame)
        var centre = Map3DPoint(0, 0, 0), plans: [LandmarkPlan] = [], units: [UnitReport] = []
        for (index, landmark) in both.enumerated() {
            let label = "\(name), \(landmark.id)"
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            let real = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let origin = builder.point(x: real.x, y: real.y, height: 0)
            let isHall = landmark.id == hall.id
            let intrusions = [true, false].map { place.room.intrusion(of: place.mesh(landmark.model(full: $0))) }
            let leastBuried = feet[index].map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min() ?? -.infinity
            units.append(UnitReport(
                name: label, isHall: isHall, built: built.contains(landmark.id),
                moved: hypot(place.centre.x - origin.x, place.centre.z - origin.z),
                railsDrawn: place.rails?.drawn, expectedRails: isHall ? 13.7 : shalunRails,
                share: place.share, shareLimit: isHall ? 0.015 : 0.001,
                intrusions: intrusions, leastFootBuried: leastBuried
            ))
            if isHall { centre = place.centre }
            plans.append(place.plan)
        }
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - centre.x, centre.z - p.z) }

        var stationChecks: [(String, Bool, Bool)] = []
        for station in world.stations where !station.isDepot {
            let middles = snapshot.platforms.filter { $0.platform.station == station.id }
                .compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }.map { local($0.at($0.length / 2).point) }
            guard middles.contains(where: { hypot($0.x, $0.y) < 500 }) else { continue }
            stationChecks.append((
                station.name,
                builder.state.stations.underStationLandmarks.contains(station.id),
                builder.state.platforms.laidPlatforms.contains { $0.station == station.id }
            ))
        }
        let houseInPlan = builder.state.stations.houseFootprints.contains { house in plans.contains { house.contains(where: $0.covers) } }
        let exitInPlan = builder.state.underground.exits.values.joined().contains { exit in plans.contains { $0.covers(exit.point) } }
        return ScenarioReport(
            name: name, expectedStations: expectedStations, units: units, foundStations: stationChecks.count,
            stationChecks: stationChecks, houseInPlan: houseInPlan, exitInPlan: exitInPlan
        )
    }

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

    /// Where it stands on the ground.
    nonisolated private static func feet(of landmark: Map3DLandmarkRegistration) -> [Map3DVertex] {
        [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
    }

    /// A new game begun `east` and `north` metres from it.
    nonisolated private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let origin = Map3DTainanHSRStation.registration
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: origin.latitude + north / degree,
                                             longitudeDegrees: origin.longitude + east / (degree * cos(origin.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        try Map3DWuriStationsTests.parallel(count, work)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
