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
                print("DECISION-2312 beginning \(step) \(landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, \(place.share) cut away, rails \(rails)")
                XCTAssertGreaterThan(least, 0.3, "\(landmark.id) in the air")
                // Decision 2424: the lines are level through them; of Taiwan
                // Railway's, one long face of its deck, 25 cm under the
                // rails at one end, is all the trains' room reaches (0.20%).
                XCTAssertLessThan(place.share, 0.0025, "\(landmark.id) cut away for the trains")
            }
            try checkSeam(&builder, snapshot, frame, "beginning \(step)")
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
        for (name, bought) in [
            ("nothing", []), ("TRA's station alone", ["@tra_sched"]), ("the MRT's station alone", ["@tmrt"]), ("the Green Line", ["tmrt:TG"]),
            ("TRA's station, then the Green Line", ["@tra_sched", "tmrt:TG"]), ("the Green Line, then TRA's station", ["tmrt:TG", "@tra_sched"]),
        ] as [(String, [String])] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            for item in bought {
                if item.hasPrefix("@") { try Self.buySongzhu(String(item.dropFirst()), on: session) } else { _ = try SharedStationLayoutTests.buy([item], on: session) }
            }
            try check(session, name, tra: bought.contains("@tra_sched"), mrt: bought.contains("@tmrt") || bought.contains("tmrt:TG"),
                      traOnTheGround: bought == ["tmrt:TG", "@tra_sched"])
        }
        try check(try await Map3DStudioStationPlacementTests.demo(at: "松竹", in: "tra_sched", laid: true), "the demo", tra: true, mrt: true)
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

    private func check(_ session: GameSession, _ name: String, tra: Bool, mrt: Bool, traOnTheGround: Bool = false) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        for (landmark, bought) in [(Self.tra, tra), (Self.mrt, mrt)] {
            let what = "\(name): \(landmark.id)"
            var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            print("DECISION-2312 \(what): rails \(place.rails?.drawn ?? -1) share \(place.share) stands \(place.stands)")
            XCTAssertTrue(built.contains(landmark.id), what)
            // On the ground TRA's rails are not the storey the model was
            // built round: it keeps its own height, the trains running
            // through its ground floor. The MRT's station bought by itself
            // is one track, laid 8 m west of the real ones, along the edge
            // of the roof.
            let low = traOnTheGround && landmark.id == Self.tra.id, aside = bought && landmark.id == Self.mrt.id && !tra && world.acquisition(of: "tmrt:TG") == nil
            // Decision 2424: not bought, one long face of TRA's deck (0.20%).
            let face = !tra && landmark.id == Self.tra.id
            XCTAssertLessThan(place.share, low ? 0.12 : aside ? 0.05 : face ? 0.0025 : 0.001, "\(what): cut away for the trains")
            XCTAssertEqual(place.rails == nil, low, what)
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
                XCTAssertEqual(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, low, "\(what): the game's platforms")
            }
            XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(what): a station house in it")
            XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(what): an entrance in it")
            try Map3DDaqingStationsTests.checkStreets(landmark, &builder, place, frame, name, reach: (60, 120))
            try Map3DDaqingStationsTests.checkBuildings(landmark, &builder, place, frame, name)
            try checkSeam(&builder, snapshot, frame, what)
        }
    }

    /// The two floors at one height along the seam and the two roofs over
    /// it, 6 mm between them, and nothing of one station over or under the
    /// other.
    private func checkSeam(_ builder: inout Map3DScene.Builder, _ snapshot: RailwaySnapshot, _ frame: RealWorldFrame, _ name: String) throws {
        let part = try XCTUnwrap(Self.mrt.station?.connection), top = try XCTUnwrap(part.roof)
        let metro = builder.stationLandmarkPlace(Self.mrt, snapshot: snapshot, frame: frame)
        let railway = builder.stationLandmarkPlace(Self.tra, snapshot: snapshot, frame: frame)
        for full in [true, false] {
            let near = Self.mrt.model(full: full), mesh = metro.stood(near)
            func roof(_ model: LandmarkMesh, _ stood: Map3DMesh, _ up: Float, _ holds: (Map3DVertex) -> Bool) throws -> Float {
                stood.vertices[try XCTUnwrap(model.vertices.firstIndex { $0.nz > 0.9 && abs($0.z - up) < 0.011 && holds($0) })].y
            }
            for other in [true, false] {
                let landing = Self.tra.model(full: other), across = railway.stood(landing), what = "\(name): \(full) \(other)"
                for (a, b) in zip(Self.mrtSeam, Self.traSeam) {
                    let p = mesh.vertices[try Map3DDaqingStationsTests.corner(of: near, at: a, up: part.seam.z)].position
                    let q = across.vertices[try Map3DDaqingStationsTests.corner(of: landing, at: b, up: part.otherSeam.z)].position
                    XCTAssertEqual(p.y, q.y, accuracy: 0.001, "\(what): a step at the seam")
                    XCTAssertEqual(hypot(p.x - q.x, p.z - q.z), 0.006, accuracy: 0.003, "\(what): the seam")
                }
                XCTAssertEqual(try roof(near, mesh, top.seam) { part.holds(x: $0.x, y: $0.y) },
                               try roof(landing, across, top.other) { abs($0.x - part.otherSeam.x) < 6 && abs($0.y - part.otherSeam.y) < 3 },
                               accuracy: 0.02, "\(what): a step in the roof")
                XCTAssertLessThan(Map3DDaqingStationsTests.overlap(mesh, across), 0.001, "\(what): one station in the other")
            }
            if full {
                let joined = try XCTUnwrap(metro.joined), roof = try XCTUnwrap(joined.roof)
                print("DECISION-2312 \(name): the seam \(joined.at.y - metro.ground - Self.mrt.sink) m over the metro's street, "
                    + "\(joined.at.y - metro.height(of: part.seam.z)) m over its own floor, the roof \(roof - joined.at.y) m over that, "
                    + "\(metro.height(of: 10.96) - roof) m under the station house")
            }
        }
    }

    // MARK: -

    /// The ends of the seam on each model, from the studio's measurements.
    private static let mrtSeam: [SIMD2<Float>] = [.init(49.74, -55.38), .init(50.48, -51.41)]
    private static let traSeam: [SIMD2<Float>] = [.init(-10.71, 50.17), .init(-9.97, 54.14)]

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
        let world = try world(east: 0, north: 0)
        let (builder, _) = try Map3DStationLandmarksTests.built(round: mrt, world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                railways: try BundledRealData.railways())
        return (builder, world.railwaySnapshot(), try XCTUnwrap(RealWorldFrame(world: world)))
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
