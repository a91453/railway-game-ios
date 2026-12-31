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
    private static let hall = Map3DTaoyuanHSRStation.registration, airport = Map3DTaoyuanHSRStation.airportMRT
    /// The two halves' middles, metres east and north of the studio's origin.
    private static let hallMiddle = SIMD2<Float>(31.91, -52.43), airportMiddle = SIMD2<Float>(-34.70, 31.33)

    /// Every triangle kept, near and far in one box; only their upright
    /// panes are glass; the fifty white columns and the roofs' rims of the
    /// hall, and A18's skylights and struts, floodlit from near and far, and
    /// little else is; the study they replace gone.
    func testTheModelsAreTheStudios() throws {
        XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - Self.hall.latitude, $0.origin.longitude - Self.hall.longitude) < 0.005 })
        var near = 0, far = 0
        for (landmark, triangles) in [(Self.hall, (5_216, 1_784)), (Self.airport, (3_468, 1_428))] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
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
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var least = Float.infinity, over = -Float.infinity, share = Float(0), step = Float(0)
        for beginning in 0..<16 {
            let world = try Self.world(east: Double(beginning % 4) * 16, north: Double(beginning / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.hall, world: world, heights: heights, railways: railways)
            let places = [Self.hall, Self.airport].map { builder.stationLandmarkPlace($0, snapshot: world.railwaySnapshot(), frame: frame) }
            XCTAssertNil(places[0].rails)
            XCTAssertNotNil(places[1].rails)
            XCTAssertEqual(places[1].centre.x - places[0].centre.x, Self.airportMiddle.x - Self.hallMiddle.x, accuracy: 0.1)
            XCTAssertEqual(places[0].centre.z - places[1].centre.z, Self.airportMiddle.y - Self.hallMiddle.y, accuracy: 0.1)
            step = max(step, abs(places[0].ground - places[1].ground))
            for (landmark, place) in zip([Self.hall, Self.airport], places) {
                XCTAssertTrue(built.contains(landmark.id))
                share = max(share, place.share)
                for full in [true, false] {
                    for foot in landmark.model(full: full).vertices where foot.z < 0.01 {
                        let ground = builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - place.ground
                        least = min(least, ground)
                        over = max(over, ground)
                    }
                }
            }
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
        let world = try Self.world(east: 0, north: 0)
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.hall, world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                railways: try BundledRealData.railways())
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let places = [Self.hall, Self.airport].map { builder.stationLandmarkPlace($0, snapshot: snapshot, frame: frame) }
        let origin = SIMD2(places[0].centre.x, -places[0].centre.z) - Self.hallMiddle
        var points: Set<SIMD2<Float>> = []
        for (landmark, middle) in [(Self.hall, Self.hallMiddle), (Self.airport, Self.airportMiddle)] {
            for full in [true, false] { points.formUnion(landmark.model(full: full).vertices.map { SIMD2($0.x, $0.y) + middle }) }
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
        for (name, ids, stations) in [("nothing", [], 0), ("Airport", [airport], 1), ("THSR", [highSpeed], 1), ("both", [highSpeed, airport], 2),
                                      ("both, the Airport first", [airport, highSpeed], 2)] as [(String, [String], Int)] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(ids, on: session)
            try check(session, name, stations: stations, airportLaid: ids.contains(airport))
        }
        for (name, system) in [("桃園", "thsr_sched"), ("高鐵桃園站", "tymc")] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(name, in: system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
            try check(session, "\(system) alone", stations: 1, airportLaid: system == "tymc", alone: true)
        }
    }

    private func check(_ session: GameSession, _ name: String, stations: Int, airportLaid: Bool, alone: Bool = false) throws {
        let world = session.world, snapshot = world.railwaySnapshot()
        var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.hall, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let places = [Self.hall, Self.airport].map { builder.stationLandmarkPlace($0, snapshot: snapshot, frame: frame) }
        for (landmark, place) in zip([Self.hall, Self.airport], places) {
            XCTAssertTrue(built.contains(landmark.id), "\(name): \(landmark.id)")
            for full in [true, false] {
                XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): \(landmark.id) in the trains' room")
            }
        }
        // Measured: A18 loses 2.0 % over the line bought; the hall 5.8 % at
        // its own station bought alone (15 % and it would not stand).
        // The high-speed line is under the ground: nothing of the hall is
        // cut but where its station alone is bought, which is laid on the
        // ground.
        if !(alone && !airportLaid) { XCTAssertEqual(places[0].share, 0, accuracy: 0.0001, name) }
        XCTAssertLessThan(places[0].share, 0.08, name)
        XCTAssertLessThan(places[1].share, airportLaid ? 0.03 : 0.0001, name)
        let rails = try XCTUnwrap(places[1].rails, name)
        XCTAssertEqual(rails.model, 16.38)
        XCTAssertGreaterThan(rails.drawn, 9.5, name)
        XCTAssertLessThan(rails.drawn, 13, name)

        // The game's stations there are theirs, with no house or entrance of
        // their own in them, and no platform of the Airport MRT's.
        var found = 0
        for station in world.stations where !station.isDepot {
            let paths = snapshot.platforms.filter { $0.platform.station == station.id }.compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }
            guard paths.contains(where: { path in
                let middle = path.at(path.length / 2).point
                return hypot(middle.x - places[0].centre.x, middle.z - places[0].centre.z) < 300
            }) else { continue }
            found += 1
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), "\(name): \(station.name)")
            // The high-speed station bought alone is laid on the ground.
            XCTAssertEqual(builder.state.platforms.laidPlatforms.filter { $0.station == station.id }.count, alone && !airportLaid ? 2 : 0, "\(name): \(station.name)")
        }
        XCTAssertEqual(found, stations, name)
        let covered = { (point: Map3DPoint) in places.contains { $0.plan.covers(point) } }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: covered) }, "\(name): a station house in them")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { covered($0.point) }, "\(name): an entrance in them")
    }

    // MARK: -

    /// A new game begun `east` and `north` metres from the hall's middle.
    private static func world(east: Double, north: Double) throws -> GameWorld {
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
