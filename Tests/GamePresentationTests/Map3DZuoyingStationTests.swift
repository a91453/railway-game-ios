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
    private static let landmark = Map3DZuoyingStation.registration
    /// The studio's 0, its floor and its rails, over the model's foot.
    private static let floor: Float = 4
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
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

    /// Every triangle kept, near and far in one box, a centimetre from
    /// where the studio measured it; only its upright panes are glass.
    func testTheModelIsTheStudios() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - landmark.latitude, $0.origin.longitude - landmark.longitude) < 0.005 },
                     "the study it replaces")
        for (full, triangles) in [(true, 9_412), (false, 3_848)] {
            let model = landmark.model(full: full), name = full ? "near" : "far"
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
        let landmark = Self.landmark
        let models = [landmark.model(full: true), landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        let floors = models.flatMap(Self.floors)
        XCTAssertGreaterThan(floors.count, 5_000)
        let railways = try BundledRealData.railways()
        var least = Float.infinity, over = -Float.infinity, shown = Float(0)
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            for real in [railways, nil] {
                var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world,
                                                                           heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), railways: real)
                XCTAssertTrue(built.contains(landmark.id))
                let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
                XCTAssertEqual(place.rails == nil, real == nil)
                let up = (place.rails?.drawn ?? Self.floor) - Self.floor
                let sunk = feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min() ?? 0
                let above = floors.map { place.ground + $0.z + up - builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) }
                least = min(least, sunk)
                over = max(over, -above.min()!)
                shown = max(shown, above.max()!)
                XCTAssertLessThan(place.share, 0.001)
            }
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
        let landmark = Self.landmark, world = try Self.world(east: 0, north: 0)
        let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: heights, railways: try BundledRealData.railways())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let points = Set([landmark.model(full: true), landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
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
        let lines: [(name: String, ids: [String], stations: Int)] = [
            ("nothing", [], 0), ("Pingtung", [RealBranchLine.pingtungLine], 1), ("Red", ["krtc:KR"], 1),
            ("THSR", [RealBranchLine.taiwanHighSpeedRail], 1),
            ("all", [RealBranchLine.taiwanHighSpeedRail, "krtc:KR", RealBranchLine.pingtungLine], 2),
        ]
        for (name, ids, stations) in lines {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(ids, on: session)
            try check(session, name, stations: stations)
        }
        for (name, system) in [("新左營", "tra_sched"), ("左營", "thsr_sched"), ("左營", "krtc")] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(name, in: system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
            try check(session, "\(system) alone", stations: 1, alone: true)
        }
    }

    private func check(_ session: GameSession, _ name: String, stations: Int, alone: Bool = false) throws {
        let landmark = Self.landmark, world = session.world, snapshot = world.railwaySnapshot()
        var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "\(name): moved")
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - place.centre.x, place.centre.z - p.z) }

        // Measured: none of it is cut over the lines; at a station bought
        // by itself up to 0.44 % of it (15 % and it would not stand).
        XCTAssertLessThan(place.share, 0.01, name)
        for full in [true, false] {
            let cut = place.room.intrusion(of: place.stood(landmark.model(full: full)))
            if !alone { XCTAssertEqual(cut, 0, accuracy: 0.01, "\(name): cut") }
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): in the trains' room")
        }

        // Its rails 4.6 to 5.6 m over the model's foot, so its floors over
        // the ground everywhere and its feet all the way down into it.
        let rails = try XCTUnwrap(place.rails, name)
        XCTAssertEqual(rails.model, Self.floor)
        XCTAssertGreaterThan(rails.drawn, 4.5, name)
        XCTAssertLessThan(rails.drawn, 5.7, name)
        let up = rails.drawn - Self.floor
        let above = Self.floors(of: landmark.model(full: true)).map {
            place.ground + $0.z + up - builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y)
        }
        XCTAssertGreaterThan(try XCTUnwrap(above.min()), 0.5, "\(name): the ground over its floors")
        XCTAssertLessThan(try XCTUnwrap(above.max()), 4, "\(name): its floors high over the ground")
        for foot in landmark.model(full: true).vertices where foot.z < 0.01 {
            XCTAssertLessThan(place.ground, builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - 1, "\(name): in the air")
        }

        // The game's stations there are its, with no house, platform or
        // entrance of their own.
        var found = 0
        for station in world.stations where !station.isDepot {
            let middles = snapshot.platforms.filter { $0.platform.station == station.id }
                .compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }.map { local($0.at($0.length / 2).point) }
            guard middles.contains(where: { hypot($0.x, $0.y) < 300 }) else { continue }
            found += 1
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), "\(name): \(station.name)")
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): \(station.name)'s platforms")
        }
        XCTAssertEqual(found, stations, name)
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")
    }

    // MARK: -

    /// A new game begun `east` and `north` metres from it.
    private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    /// Spots a metre apart on the lowest level faces of `model` from its
    /// floor to its platforms' tops.
    private static func floors(of model: LandmarkMesh) -> [SIMD3<Float>] {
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
