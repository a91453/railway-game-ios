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
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (builder, _) = try Map3DStationLandmarksTests.built(round: Self.landmark, world: world,
                                                                heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                railways: try BundledRealData.railways())
        let at = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let middle = builder.point(x: at.x, y: at.y, height: 0)
        // Along the platforms, 100 m east of the origin and 40 m north.
        let near = builder.state.realTrains.realTrackLines.filter { line in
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
        let railways = try BundledRealData.railways()
        var least = Float.infinity, most = -Float.infinity, share = Float(0)
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            for unit in [Self.landmark, Self.grounds] {
                var (builder, built) = try Map3DStationLandmarksTests.built(round: unit, world: world,
                                                                            heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), railways: railways)
                XCTAssertTrue(built.contains(unit.id))
                let place = builder.stationLandmarkPlace(unit, snapshot: world.railwaySnapshot(), frame: frame)
                share = max(share, place.share)
                for full in [true, false] {
                    for foot in unit.model(full: full).vertices where foot.z < 0.01 {
                        let over = builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - place.ground
                        least = min(least, over)
                        most = max(most, over)
                    }
                }
            }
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
        let world = try Self.world(east: 0, north: 0)
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.landmark, world: world,
                                                                heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                railways: try BundledRealData.railways())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = builder.stationLandmarkPlace(Self.landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let points = Set([Self.landmark, Self.grounds].flatMap { [$0.model(full: true), $0.model(full: false)] }.flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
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
                XCTAssertFalse(points.contains { Self.inside($0, ring) }, "the building round \(middle) stands in it")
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
        let lines: [(name: String, ids: [String], stations: Int)] = [
            ("nothing", [], 0), ("Green", ["tmrt:TG"], 1), ("THSR", [RealBranchLine.taiwanHighSpeedRail], 1),
            ("both", [RealBranchLine.taiwanHighSpeedRail, "tmrt:TG"], 2),
        ]
        for (name, ids, stations) in lines {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(ids, on: session)
            try check(session, name, stations: stations)
        }
        for (name, system) in [("新烏日", "tra_sched"), ("台中", "thsr_sched")] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(name, in: system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
            try check(session, "\(system) alone", stations: 1)
        }
    }

    private func check(_ session: GameSession, _ name: String, stations: Int) throws {
        let world = session.world, snapshot = world.railwaySnapshot()
        var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var plans: [LandmarkPlan] = [], centre = Map3DPoint.zero
        for unit in [Self.landmark, Self.grounds] {
            let place = builder.stationLandmarkPlace(unit, snapshot: snapshot, frame: frame), what = "\(name): \(unit.id)"
            XCTAssertTrue(built.contains(unit.id), what)
            XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "\(what) moved")
            // Measured: up to 9.1 % (the MRT bought by itself, its trains
            // through the concourse); 15 % and it would not stand.
            XCTAssertLessThan(place.share, 0.12, what)
            for full in [true, false] {
                XCTAssertEqual(place.room.intrusion(of: place.mesh(unit.model(full: full))), 0, accuracy: 0.05, "\(what) in the trains' room")
            }
            // The hall on the High Speed Rail's rails at the real ones'
            // height, 18.4 m over the ground (decision 2254), not the MRT's:
            // neither pressed nor stretched; the rest as it was built.
            if unit.id == Self.landmark.id {
                let rails = try XCTUnwrap(place.rails, what)
                XCTAssertEqual(rails.drawn - unit.sink, 18.4, accuracy: 0.1, what)
                XCTAssertEqual(rails.drawn / rails.model, 1, accuracy: 0.01, what)
            } else {
                XCTAssertNil(place.rails, what)
            }
            plans.append(place.plan)
            centre = place.centre
        }
        // The game's stations there are its, with no house, platform or
        // entrance of their own.
        var found = 0
        for station in world.stations where !station.isDepot {
            let middles = snapshot.platforms.filter { $0.platform.station == station.id }
                .compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }.map { $0.at($0.length / 2).point }
            guard middles.contains(where: { hypot($0.x - centre.x, $0.z - centre.z) < 400 }) else { continue }
            found += 1
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), "\(name): \(station.name)")
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): \(station.name)'s platforms")
        }
        XCTAssertEqual(found, stations, name)
        for plan in plans {
            XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: plan.covers) }, "\(name): a station house in it")
            XCTAssertFalse(builder.state.underground.exits.values.joined().contains { plan.covers($0.point) }, "\(name): an entrance in it")
        }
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
