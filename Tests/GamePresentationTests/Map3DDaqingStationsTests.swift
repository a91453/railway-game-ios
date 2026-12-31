import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2308: Taiwan Railway's Daqing and the Taichung MRT's 125 m to
/// the west, the studio's two models on their viaducts and the bridge
/// between them: as they were passed; their feet in the ground wherever the
/// game began; each on its own line's rails, whichever is bought, with none
/// of the game's own buildings and platforms in either; and the metro's end
/// of the bridge level with Taiwan Railway's platform, however far apart the
/// two lines' rails are.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDaqingStationsTests: XCTestCase {
    private static let tra = Map3DDaqingTRAStation.registration
    private static let mrt = Map3DDaqingMRTStation.registration

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright panes are
    /// glass.
    func testTheModelsAreTheStudios() throws {
        for (landmark, counts, box) in [
            (Self.tra, (8_996, 3_840), [-83.22, 91.55, -59.44, 68.31, 0, 19.22]),
            (Self.mrt, (8_958, 3_914), [-45.95, 50.18, -48.26, 35.66, 0, 31.34]),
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

    /// The two ends of the seam are corners of both models' floors, and the
    /// metro's part that goes with Taiwan Railway's floor is its bridge: all
    /// of what is over the street east of the station house, and no more.
    func testTheConnection() throws {
        let part = try XCTUnwrap(Self.mrt.station?.connection)
        XCTAssertEqual(part.landmark, Self.tra.id)
        XCTAssertNil(Self.tra.station?.connection, "the two do not wait for each other")
        for (landmark, seam, ends) in [(Self.mrt, part.seam, Self.mrtSeam), (Self.tra, part.otherSeam, Self.traSeam)] {
            let middle = (ends[0] + ends[1]) * 0.5
            XCTAssertLessThan(hypot(middle.x - seam.x, middle.y - seam.y), 0.01, landmark.id)
            for full in [true, false] {
                for end in ends { _ = try Self.corner(of: landmark.model(full: full), at: end, up: seam.z) }
            }
        }
        for full in [true, false] {
            let model = Self.mrt.model(full: full), held = model.vertices.filter { part.holds(x: $0.x, y: $0.y) }
            XCTAssertGreaterThan(held.count, 500)
            XCTAssertTrue(held.allSatisfy { $0.z < 1.61 || $0.z > 9.4 }, "nothing starts halfway up")
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, no floor is under it,
    /// each stands on its own line's rails with nothing in the trains' way,
    /// and the bridge meets the platform.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.mrt, world: world, heights: heights, railways: railways)
            for landmark in [Self.tra, Self.mrt] {
                XCTAssertTrue(built.contains(landmark.id), landmark.id)
                let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
                let rails = try XCTUnwrap(place.rails, landmark.id).drawn
                let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
                let floors = landmark.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > landmark.sink - 0.02 && $0.z < landmark.sink + 2 }
                func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
                let least = feet.map(ground).min()!, covered = floors.map { ground($0) - $0.z }.max()!
                print("DECISION-2308 beginning \(step) \(landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, \(place.share) cut away, rails \(rails)")
                XCTAssertGreaterThan(least, 0.3, "\(landmark.id) in the air")
                // The metro's floors are level and its rails, before the line
                // is bought, are not quite: at two of the 16 up to 0.2%.
                XCTAssertLessThanOrEqual(place.share, landmark.id == Self.tra.id ? 0 : 0.005, "\(landmark.id) cut away for the trains")
            }
            try checkSeam(&builder, snapshot, frame, "beginning \(step)")
        }
    }

    /// With each station bought by itself, with the Green Line, with that
    /// and TRA's station, and with the demo's TRA (its main line is not on
    /// sale): each on its own rails and clear of the trains, nothing of the
    /// game's own stations in it, no street through it, of the map's
    /// buildings only their own gone, and the bridge level.
    func testTheyStandOverTheirLinesAndStations() async throws {
        for (name, lines, stations) in [
            ("nothing", [], []), ("TRA's station alone", [], ["tra_sched"]), ("the MRT's station alone", [], ["tmrt"]),
            ("the Green Line", ["tmrt:TG"], []), ("the Green Line and TRA's station", ["tmrt:TG"], ["tra_sched"]),
        ] as [(String, [String], [String])] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(lines, on: session)
            for system in stations { try Self.buyDaqing(system, on: session) }
            try check(session, name, tra: stations.contains("tra_sched"), mrt: !lines.isEmpty || stations.contains("tmrt"))
        }
        try check(try await Map3DStudioStationPlacementTests.demo(at: "大慶", in: "tra_sched", laid: true), "the demo", tra: true, mrt: true)
    }

    /// With Taiwan Railway's station not standing (its model in the way of
    /// the trains there), the metro's stands all the same, its bridge at its
    /// own floors.
    func testTheMetroStandsWithoutTheOther() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.mrt, world: world,
                                                                heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                railways: try BundledRealData.railways())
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
        let part = try XCTUnwrap(Self.mrt.station?.connection)
        for full in [true, false] {
            let model = Self.mrt.model(full: full), one = joined.stood(model), two = alone.stood(model)
            XCTAssertEqual(one.vertices.count, two.vertices.count)
            var moved = 0
            for (vertex, (a, b)) in zip(model.vertices, zip(one.vertices, two.vertices)) {
                XCTAssertEqual(b.y, alone.height(of: vertex.z), accuracy: 0.001)
                if part.holds(x: vertex.x, y: vertex.y) {
                    moved += 1
                    if vertex.z <= part.above { XCTAssertEqual(a.y, b.y, "a foot off the ground") }
                } else if a.position != b.position {
                    return XCTFail("moved with the bridge: \(vertex.position)")
                }
            }
            XCTAssertGreaterThan(moved, 100)
        }
    }

    // MARK: -

    private func check(_ session: GameSession, _ name: String, tra: Bool, mrt: Bool) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        for (landmark, bought) in [(Self.tra, tra), (Self.mrt, mrt)] {
            let what = "\(name): \(landmark.id)"
            var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            print("DECISION-2308 \(what): rails \(place.rails?.drawn ?? -1) share \(place.share) stands \(place.stands)")
            XCTAssertTrue(built.contains(landmark.id), what)
            XCTAssertLessThan(place.share, 0.01, "\(what): cut away for the trains")
            XCTAssertNotNil(place.rails, what)
            for full in [true, false] {
                XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(what): in the trains' room")
            }
            // The game's stations it stands for: its own, and no other.
            let games = world.stations.filter { station in
                !station.isDepot && snapshot.platforms.contains { platform in
                    guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                    return place.plan.covers(path.at(path.length / 2).point)
                }
            }
            XCTAssertEqual(games.count, bought ? 1 : 0, "\(what): \(games.map(\.name))")
            for station in games {
                XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), what)
                XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(what): the game's platforms")
            }
            XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(what): a station house in it")
            XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(what): an entrance in it")
            try Self.checkStreets(landmark, &builder, place, frame, name)
            try Self.checkBuildings(landmark, &builder, place, frame, name)
            try checkSeam(&builder, snapshot, frame, what)
        }
    }

    /// The two floors at one height along the seam, 6 mm between them, and
    /// nothing of one station over or under the other.
    private func checkSeam(_ builder: inout Map3DScene.Builder, _ snapshot: RailwaySnapshot, _ frame: RealWorldFrame, _ name: String) throws {
        let part = try XCTUnwrap(Self.mrt.station?.connection)
        let metro = builder.stationLandmarkPlace(Self.mrt, snapshot: snapshot, frame: frame)
        let railway = builder.stationLandmarkPlace(Self.tra, snapshot: snapshot, frame: frame)
        let own = metro.height(of: part.seam.z)
        for full in [true, false] {
            let near = Self.mrt.model(full: full), mesh = metro.stood(near)
            for other in [true, false] {
                let platform = Self.tra.model(full: other), across = railway.stood(platform), what = "\(name): \(full) \(other)"
                for (a, b) in zip(Self.mrtSeam, Self.traSeam) {
                    let p = mesh.vertices[try Self.corner(of: near, at: a, up: part.seam.z)].position
                    let q = across.vertices[try Self.corner(of: platform, at: b, up: part.otherSeam.z)].position
                    XCTAssertEqual(p.y, q.y, accuracy: 0.001, "\(what): a step at the seam")
                    XCTAssertEqual(hypot(p.x - q.x, p.z - q.z), 0.006, accuracy: 0.003, "\(what): the seam")
                }
                XCTAssertLessThan(Self.overlap(mesh, across), 0.001, "\(what): one station in the other")
            }
            if full {
                let floor = try XCTUnwrap(metro.joined).at.y
                print("DECISION-2308 \(name): the seam \(floor), \(floor - own) m over the metro's own floor")
            }
        }
    }

    /// No street within `reach` metres east or north of `landmark` runs
    /// through anything of it.
    static func checkStreets(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder, _ place: Map3DScene.Builder.StationLandmarkPlace,
                             _ frame: RealWorldFrame, _ name: String, reach: (east: Float, north: Float) = (95, 75)) throws {
        let stood = [true, false].map { place.stood(landmark.model(full: $0)) }
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        var under = 0, least = Float.infinity
        for road in Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                    guard abs(at.x - place.centre.x) < reach.east, abs(at.z - place.centre.z) < reach.north,
                          let lowest = stood.compactMap({ Map3DWuriStationsTests.lowest(of: $0, over: at) }).min() else { continue }
                    under += 1
                    least = min(least, lowest - builder.drawnGround(x: at.x, z: at.z))
                }
            }
        }
        print("\(name): \(landmark.id): streets under it: \(under) places, \(least) m")
        XCTAssertGreaterThan(least, 4.5, "\(name): \(landmark.id): a street through it")
    }

    /// Of the map's buildings within 200 m only its own are not drawn, and
    /// none of the others, more than `least` of them, is under anything of it.
    static func checkBuildings(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder, _ place: Map3DScene.Builder.StationLandmarkPlace,
                               _ frame: RealWorldFrame, _ name: String, drawing least: Int = 20) throws {
        let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let origin = builder.point(x: spot.x, y: spot.y, height: 0)
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - origin.x, origin.z - p.z) }
        let points = Set([true, false].flatMap { place.stood(landmark.model(full: $0)).vertices }.map { local($0.position) })
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [SIMD2<Float>] = [], drawn = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { local(builder.point(x: $0.x, y: $0.y, height: 0)) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 200, abs(middle.y) < 200 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if triangles(alone) == placed {
                gone.append(middle)
            } else {
                drawn += 1
                XCTAssertFalse(points.contains { Map3DWuriStationsTests.inside($0, ring) }, "\(name): the building round \(middle) stands in \(landmark.id)")
            }
        }
        print("\(name): \(landmark.id): buildings gone \(gone), drawn \(drawn)")
        XCTAssertGreaterThan(drawn, least, landmark.id)
    }

    // MARK: -

    /// The ends of the seam on each model, from the studio's measurements.
    private static let mrtSeam: [SIMD2<Float>] = [.init(50.18, 1.66), .init(48.22, 4.6)]
    private static let traSeam: [SIMD2<Float>] = [.init(-70.48, -32.34), .init(-72.44, -29.4)]

    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    /// Its vertex at `spot`, `up` metres over its foot.
    static func corner(of model: LandmarkMesh, at spot: SIMD2<Float>, up: Float) throws -> Int {
        try XCTUnwrap(model.vertices.firstIndex { abs($0.x - spot.x) < 0.011 && abs($0.y - spot.y) < 0.011 && abs($0.z - up) < 0.011 }, "\(spot) \(up)")
    }

    /// The most ground, square metres, one triangle of `a` and one of `b`
    /// both cover, seen from above.
    static func overlap(_ a: Map3DMesh, _ b: Map3DMesh) -> Float {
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

    /// Buys `system`'s Daqing by itself, as its pin's card does.
    private static func buyDaqing(_ system: String, on session: GameSession) throws {
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station("大慶", in: system)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
    }

    /// A new game begun `east` and `north` metres from TRA's.
    private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: tra.latitude + north / degree,
                                             longitudeDegrees: tra.longitude + east / (degree * cos(tra.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }
}
