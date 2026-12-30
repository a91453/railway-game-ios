import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2446: the high-speed Hsinchu Station and Taiwan Railway's Liujia
/// beside it, one model of the studio's in two landmarks: as it was passed;
/// their feet in the ground wherever the game began; each on its own line's
/// rails, whichever is bought, clear of the trains, with none of the game's
/// own buildings and platforms in either and room over every street; people
/// waiting on their own platforms; and the curved bridge level with a floor
/// of each at its two ends.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DHsinchuHSRStationTests: XCTestCase {
    private static let hsr = Map3DHsinchuHSRStation.registration
    private static let tra = Map3DLiujiaTRAStation.registration

    /// Every near triangle the studio passed, 8,404 in the two, and of its
    /// 3,416 far ones all but 272 of Liujia's that nothing shows (buried in
    /// another part or in the ground, or a mullion's ends); each in the box
    /// it was measured in; and only the halls' upright green panes are glass.
    func testTheModelsAreTheStudios() throws {
        var near = 0, far = 0
        for (landmark, counts, box) in [
            (Self.hsr, (6_672, 2_300), [-47.01, 78.66, -219.27, 170.56, 0, 28.94]),
            (Self.tra, (1_732, 844), [-19.06, 19.06, -66.49, 66.49, 0, 23.89]),
        ] as [(Map3DLandmarkRegistration, (Int, Int), [Float])] {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
            near += counts.0
            far += counts.1
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? counts.0 : counts.1, name)
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()], box) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: full ? 0.02 : 0.25, name)
                }
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
                XCTAssertFalse(glass.isEmpty, name)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.patinaGreen && abs($0.nz) < 0.5 }, name)
            }
        }
        XCTAssertEqual(near, 8_404)
        XCTAssertEqual(far, 3_144)
        XCTAssertLessThan(Double(far) / Double(near), 0.45)
    }

    /// Decision 625's study, of both stations in one, is gone: nothing else
    /// is put on the map where they stand.
    func testTheStudyIsGone() {
        XCTAssertFalse(Map3DStationExteriorBatch1.Station.allCases.contains { $0.rawValue.contains("hsr") })
        XCTAssertNil(Map3DStationExteriorBatch1.study(for: .hsrHsinchu))
    }

    /// The bridge is all that moves with Liujia: what of the high-speed
    /// station's roof is over its near end stays, and its far end goes all
    /// the way.
    func testTheConnection() throws {
        let part = try XCTUnwrap(Self.hsr.station?.connection), (from, to) = try XCTUnwrap(part.easing)
        XCTAssertEqual(part.landmark, Self.tra.id)
        XCTAssertNil(Self.tra.station?.connection, "the two do not wait for each other")
        XCTAssertTrue(part.climbs)
        for full in [true, false] {
            let model = Self.hsr.model(full: full)
            let moves = model.vertices.filter { part.holds(x: $0.x, y: $0.y) && part.eased(x: $0.x, y: $0.y) > 0 }
            XCTAssertGreaterThan(moves.count, 200)
            // The bridge's top is its masts', and the station's eaves, on
            // the same ground, reach 24.5 m.
            XCTAssertLessThan(try XCTUnwrap(moves.map(\.z).max()), 15.53)
            XCTAssertTrue(moves.allSatisfy { $0.x < -16 && $0.y < -20 })
            // West and south of the seam's middle there is only the bridge.
            XCTAssertTrue(model.vertices.allSatisfy { $0.x > -30 || $0.y > -40 || $0.y < -90 || part.holds(x: $0.x, y: $0.y) }, "a part of it left behind")
            XCTAssertGreaterThan(Self.end(of: model, part).count, 1)
        }
        XCTAssertEqual(part.eased(x: from.x, y: from.y), 0)
        XCTAssertEqual(part.eased(x: to.x, y: to.y), 1)
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, no floor is under it,
    /// each stands on its own line's rails with nothing in the trains' way,
    /// and the bridge meets both.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.hsr, world: world, heights: heights, railways: railways)
            for landmark in [Self.hsr, Self.tra] {
                XCTAssertTrue(built.contains(landmark.id), landmark.id)
                let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
                let rails = try XCTUnwrap(place.rails, landmark.id)
                func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
                let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
                let floors = landmark.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > 2.5 && $0.z < 6 }
                XCTAssertFalse(floors.isEmpty)
                let least = feet.map(ground).min()!, covered = floors.map { ground($0) - $0.z }.max()!
                print("DECISION-2446 beginning \(step) \(landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, \(place.share) cut away, rails \(rails.drawn)")
                XCTAssertGreaterThan(least, 0.3, "\(landmark.id) in the air")
                XCTAssertLessThan(covered, 0.15, "\(landmark.id) under the ground")
                XCTAssertEqual(place.intrusion, 0, "\(landmark.id) in the trains' room")
                XCTAssertEqual(rails.drawn, rails.model, accuracy: 0.75, landmark.id)
            }
            try checkBridge(&builder, snapshot, frame, "beginning \(step)")
        }
    }

    // With nothing bought, with each line and each station by itself, with
    // both, and in the high-speed demo.
    func testNothingBought() throws { try check("nothing", Self.world(east: 0, north: 0), hsr: false, tra: false) }
    func testInTheDemo() throws { try check("the demo", HighSpeedDemoTests.opened.get(), hsr: true, tra: false, crowds: (2, 0)) }
    func testTheHighSpeedLine() throws { try bought("the high-speed line", lines: [RealBranchLine.taiwanHighSpeedRail], crowds: (2, 0)) }
    func testTheLiujiaLine() throws { try bought("the Liujia line", lines: ["tra:LIUJIA"], crowds: (0, 1)) }
    func testBothLines() throws { try bought("both lines", lines: [RealBranchLine.taiwanHighSpeedRail, "tra:LIUJIA"], crowds: (2, 1)) }
    func testTheHighSpeedStationAlone() throws { try bought("Hsinchu alone", alone: [("新竹", "thsr_sched")]) }
    func testLiujiaAlone() throws { try bought("Liujia alone", alone: [("六家", "tra_sched")]) }
    func testBothStationsAlone() throws { try bought("both alone", alone: [("新竹", "thsr_sched"), ("六家", "tra_sched")]) }

    /// On rails so low that its floors would leave the streets under it less
    /// than 4.5 m it is not drawn; as low as it is, they have that; and rails
    /// under half its own height are another storey's.
    func testNotOnLowRails() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for (landmark, across, way) in [(Self.hsr, 17.8, Map3DPoint(0.2249, 0, -0.9744)), (Self.tra, 5.5, Map3DPoint(0, 0, -1))]
            as [(Map3DLandmarkRegistration, Float, Map3DPoint)] {
            let station = try XCTUnwrap(landmark.station), model = try XCTUnwrap(station.railHeight), lowest = station.minRailHeight
            for height in [model, lowest + 0.05, lowest - 0.05, model / 2 - 0.2] {
                var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: heights)
                let ground = builder.stationLandmarkPlace(landmark, snapshot: nil, frame: frame), what = "\(landmark.id) \(height)"
                XCTAssertNil(ground.rails)
                builder.state.realTrains.realTrackLines = [([-300, 300] as [Float]).map {
                    let p = ground.centre + Map3DPoint(across, 0, 0) + way * $0
                    return Map3DPoint(p.x, ground.ground + height, p.z)
                }]
                builder.state.landmarks.stationPlaces.removeAll()
                let place = builder.stationLandmarkPlace(landmark, snapshot: nil, frame: frame)
                XCTAssertEqual(place.rails?.drawn != nil, height > model / 2, what)
                XCTAssertEqual(place.stands, height >= lowest || height < model / 2, what)
                // The lowest floor over a street is the hall's and the
                // bridge's, its underside 8.62 m over the foot as built.
                if place.stands, place.rails != nil {
                    XCTAssertGreaterThan(place.height(of: 8.62) - place.ground - landmark.sink, 4.5, what)
                    XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0, accuracy: 0.05, what)
                }
            }
        }
    }

    /// With Liujia not standing the high-speed station stands all the same,
    /// its bridge at its own floors.
    func testTheHighSpeedStationStandsWithoutTheOther() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.hsr, world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                               railways: try BundledRealData.railways())
        XCTAssertNotNil(builder.stationLandmarkPlace(Self.hsr, snapshot: snapshot, frame: frame).joined)
        let other = builder.stationLandmarkPlace(Self.tra, snapshot: snapshot, frame: frame)
        builder.state.landmarks.stationPlaces[Self.hsr.id] = nil
        builder.state.landmarks.stationPlaces[Self.tra.id] = Map3DScene.Builder.StationLandmarkPlace(
            centre: other.centre, ground: other.ground, plinths: [], rails: other.rails, keeps: other.keeps, room: other.room,
            intrusion: other.intrusion, share: 1, plan: other.plan)
        let alone = builder.stationLandmarkPlace(Self.hsr, snapshot: snapshot, frame: frame)
        XCTAssertNil(alone.joined)
        XCTAssertTrue(alone.stands)
        let model = Self.hsr.model(full: true)
        for (vertex, stood) in zip(model.vertices, alone.stood(model).vertices) {
            XCTAssertEqual(stood.y, alone.height(of: vertex.z), accuracy: 0.001)
            XCTAssertEqual(stood.x, alone.centre.x + vertex.x, accuracy: 0.001)
        }
    }

    // MARK: -

    private func bought(_ name: String, lines: [String] = [], alone: [(name: String, system: String)] = [], crowds: (hsr: Int, tra: Int) = (0, 0)) throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        for line in lines {
            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == line } }, line)
            try TimetableCheckupAllBoughtTests.buyTogether(bundle.lines.map(\.id), in: session)
        }
        for station in alone { try Map3DStationDecksTests.buyAlone(station.name, station.system, in: session) }
        try check(name, session.world, hsr: lines.contains(RealBranchLine.taiwanHighSpeedRail) || alone.contains { $0.name == "新竹" },
                  tra: lines.contains("tra:LIUJIA") || alone.contains { $0.name == "六家" }, crowds: crowds)
    }

    private func check(_ name: String, _ world: GameWorld, hsr: Bool, tra: Bool, crowds: (hsr: Int, tra: Int) = (0, 0)) throws {
        let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.hsr, world: world,
                                                                   heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                   railways: try BundledRealData.railways())
        for (landmark, bought) in [(Self.hsr, hsr), (Self.tra, tra)] {
            let what = "\(name): \(landmark.id)", place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: spot.x, y: spot.y, height: 0)
            let rails = try XCTUnwrap(place.rails, what)
            print("DECISION-2446 \(what): rails \(rails.drawn) of \(rails.model), \(rails.drawn - landmark.sink) m over the ground, "
                + "cut \(place.intrusion) m² (\(place.share)), moved \(hypot(place.centre.x - origin.x, place.centre.z - origin.z)) m")
            XCTAssertTrue(built.contains(landmark.id), what)
            XCTAssertTrue(place.stands, what)
            // Never squeezed: the game's viaducts are as high as the real
            // ones or higher.
            XCTAssertGreaterThan(rails.drawn, rails.model - 0.05, what)
            // The high-speed station goes across onto the tracks as bought
            // and clears them. Liujia's one track as bought runs on north
            // through its hall, and with the station by itself its second is
            // laid 13 m from the first, through the east wing: 1.4 to 1.6%
            // of it is cut away for them.
            XCTAssertLessThanOrEqual(place.share, bought && landmark.id == Self.tra.id ? 0.02 : 0, "\(what): cut away for the trains")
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
            XCTAssertTrue(builder.state.exteriors.stationExteriors.isEmpty, "\(what): a study in it")
            try checkStreets(landmark, &builder, place, frame, name)
            try Map3DDaqingStationsTests.checkBuildings(landmark, &builder, place, frame, name, drawing: 9)
        }
        try checkBridge(&builder, snapshot, frame, name)

        // The people waiting on the models' own platforms (decision 2438):
        // on both of the high-speed station's, and on Liujia's beside its
        // line's one track. A station bought by itself has nobody: the
        // high-speed one's two tracks are the real through ones, between
        // the platform tracks, and Liujia's two run aslant of its island.
        var decks = Map3DStationDecks()
        let found = builder.stationDecks(snapshot, frame: frame, decks: &decks)
        let met = try Map3DStationWaitingCrowdsTests.check(builder, found: found, snapshot: snapshot, frame: frame, name)
        XCTAssertEqual(met.filter { $0.deck.landmark == Self.hsr.id }.count, crowds.hsr, name)
        XCTAssertEqual(met.filter { $0.deck.landmark == Self.tra.id }.count, crowds.tra, name)
    }

    /// The map has no street under either station: those it has go round them.
    private func checkStreets(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder, _ place: Map3DScene.Builder.StationLandmarkPlace,
                              _ frame: RealWorldFrame, _ name: String) throws {
        try Map3DDaqingStationsTests.checkStreets(landmark, &builder, place, frame, name, reach: landmark.id == Self.hsr.id ? (85, 225) : (25, 72))
    }

    /// The corners of the bridge's floor at Liujia's end.
    private static func end(of model: LandmarkMesh, _ part: Map3DStationLandmark.Connection) -> [Int] {
        model.vertices.indices.filter {
            let v = model.vertices[$0]
            return v.nz > 0.9 && abs(v.z - part.seam.z) < 0.011 && hypot(v.x - part.seam.x, v.y - part.seam.y) < 3
        }
    }

    /// The bridge's floor comes out under Liujia's as it was built, inside
    /// its wall (22 cm, and as much more as Liujia is stretched), its near end is the high-speed station's
    /// own, and between them it climbs no steeper than 1 in 10.
    private func checkBridge(_ builder: inout Map3DScene.Builder, _ snapshot: RailwaySnapshot, _ frame: RealWorldFrame, _ name: String) throws {
        let hsr = builder.stationLandmarkPlace(Self.hsr, snapshot: snapshot, frame: frame)
        let tra = builder.stationLandmarkPlace(Self.tra, snapshot: snapshot, frame: frame)
        let part = try XCTUnwrap(hsr.joined).part, (from, to) = try XCTUnwrap(part.easing)
        let floor = tra.height(of: 9.48), long = hypot(to.x - from.x, to.y - from.y)
        for full in [true, false] {
            let model = Self.hsr.model(full: full), stood = hsr.stood(model)
            for corner in Self.end(of: model, part) {
                let at = stood.vertices[corner].position, own = model.vertices[corner]
                XCTAssertEqual(floor - at.y, 0.22, accuracy: 0.11, "\(name): a step at Liujia")
                XCTAssertEqual(at.x - tra.centre.x, own.x - part.seam.x + part.otherSeam.x, accuracy: 0.01, "\(name): beside its door")
                XCTAssertEqual(tra.centre.z - at.z, own.y - part.seam.y + part.otherSeam.y, accuracy: 0.01, "\(name): beside its door")
            }
            for (own, at) in zip(model.vertices, stood.vertices) where part.holds(x: own.x, y: own.y) && part.eased(x: own.x, y: own.y) == 0 {
                XCTAssertEqual(at.y, hsr.height(of: own.z), accuracy: 0.001, "\(name): off its own floor")
            }
        }
        let climb = tra.height(of: part.otherSeam.z) - hsr.height(of: part.seam.z)
        print("DECISION-2446 \(name): the bridge climbs \(climb) m in \(long) m, \(100 * climb / long)%")
        XCTAssertLessThan(abs(climb) / long, 1 / 10, name)
    }

    /// A new game begun `east` and `north` metres from it.
    private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: hsr.latitude + north / degree,
                                             longitudeDegrees: hsr.longitude + east / (degree * cos(hsr.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }
}
