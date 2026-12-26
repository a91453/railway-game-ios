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
    /// How far round it the scene is built, metres: the high-speed line's
    /// drawing has no point nearer than 1,973 m, and a smaller scene draws
    /// none of it.
    private static let reach = 2_000.0
    /// The studio's 0, the street, over the model's foot.
    private static let floor: Float = 1.2
    /// The middles of the stations' own buildings on the map, metres east
    /// and north of the hall's origin: its two platforms, the hall, the bus
    /// shelters north and south of it, and Shalun.
    private static let own: [SIMD2<Float>] = [.init(25.4, 30.0), .init(-4.3, 24.2), .init(-51.3, -12.3), .init(-100.6, 53.2), .init(-45.5, -66.2),
                                              .init(15.2, -104.9)]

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
        let railways = try BundledRealData.railways()
        var least = Float.infinity, most = -Float.infinity
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            for real in [railways, nil] {
                var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.hall, world: world,
                                                                           heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), railways: real)
                for landmark in Self.both {
                    XCTAssertTrue(built.contains(landmark.id), landmark.id)
                    let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
                    let sunk = Self.feet(of: landmark).map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }
                    XCTAssertGreaterThan(sunk.count, 80, landmark.id)
                    least = min(least, sunk.min()!)
                    most = max(most, sunk.max()!)
                }
            }
        }
        XCTAssertGreaterThan(least, 0.5, "in the air")
        XCTAssertLessThan(most, 1.6, "the ground over the hall's sill, 0.4 m over the street")
    }

    /// Of the map's buildings only its own are not drawn again. None of the
    /// others is under anything of it; and the streets that run under its
    /// upper floor have no part of it lower than 4.5 m over them.
    func testOnTheMap() throws {
        let landmark = Self.hall, world = try Self.world(east: 0, north: 0)
        let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: heights, railways: try BundledRealData.railways(), reach: Self.reach)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - place.centre.x, place.centre.z - p.z) }

        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var under = 0
        let stood = Self.both.flatMap { landmark in
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            return [true, false].map { place.stood(landmark.model(full: $0)) }
        }
        let points = Set(stood.flatMap(\.vertices).map { local($0.position) })
        for road in map.groundRoads {
            var low: [SIMD2<Float>] = []
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                    guard abs(local(at).x) < 120, abs(local(at).y) < 200 else { continue }
                    guard let lowest = stood.compactMap({ Self.lowest(of: $0, over: at) }).min() else { continue }
                    under += 1
                    if lowest - builder.drawnGround(x: at.x, z: at.z) < 4.5 { low.append(local(at)) }
                }
            }
            if road.kind != .service { XCTAssertTrue(low.isEmpty, "a street through it: \(road.kind) \(low)") }
        }
        XCTAssertGreaterThan(under, 20)

        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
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
                XCTAssertFalse(points.contains { Self.inside($0, ring) }, "the building round \(middle) stands in it")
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
        let highSpeed = RealBranchLine.taiwanHighSpeedRail, shalun = "tra:SHALUN"
        for (name, ids, stations, rails) in [("nothing", [], 0, 10.05), ("Shalun", [shalun], 1, 12.05), ("THSR", [highSpeed], 1, 10.05),
                                             ("both", [highSpeed, shalun], 2, 12.05),
                                             ("both, Shalun first", [shalun, highSpeed], 2, 12.05)] as [(String, [String], Int, Float)] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(ids, on: session)
            try check(session, name, stations: stations, shalunRails: rails)
        }
        for (name, system, rails) in [("沙崙", "tra_sched", 12.05), ("台南", "thsr_sched", 10.05)] as [(String, String, Float)] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(name, in: system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
            try check(session, "\(name) alone", stations: 1, shalunRails: rails)
        }
    }

    private func check(_ session: GameSession, _ name: String, stations: Int, shalunRails: Float) throws {
        let world = session.world, snapshot = world.railwaySnapshot()
        var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.hall, world: world, heights: session.heights, railways: session.railways,
                                                                   reach: Self.reach)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var centre = Map3DPoint(0, 0, 0), plans: [LandmarkPlan] = []
        for landmark in Self.both {
            let name = "\(name), \(landmark.id)"
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            XCTAssertTrue(built.contains(landmark.id), name)
            let real = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let origin = builder.point(x: real.x, y: real.y, height: 0)
            XCTAssertLessThan(hypot(place.centre.x - origin.x, place.centre.z - origin.z), 0.05, "\(name): moved")
            XCTAssertEqual(try XCTUnwrap(place.rails, name).drawn, landmark.id == Self.hall.id ? 13.7 : shalunRails, accuracy: 0.02, "\(name): its rails")
            XCTAssertLessThan(place.share, landmark.id == Self.hall.id ? 0.015 : 0.001, "\(name): cut away for the trains")
            for full in [true, false] {
                XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): in the trains' room")
            }
            for foot in Self.feet(of: landmark) {
                XCTAssertLessThan(place.ground, builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - 0.5, "\(name): in the air")
            }
            if landmark.id == Self.hall.id { centre = place.centre }
            plans.append(place.plan)
        }
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - centre.x, centre.z - p.z) }

        // The game's stations there are its, with no house, platform or
        // entrance of their own.
        var found = 0
        for station in world.stations where !station.isDepot {
            let middles = snapshot.platforms.filter { $0.platform.station == station.id }
                .compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }.map { local($0.at($0.length / 2).point) }
            guard middles.contains(where: { hypot($0.x, $0.y) < 500 }) else { continue }
            found += 1
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), "\(name): \(station.name)")
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): \(station.name)'s platforms")
        }
        XCTAssertEqual(found, stations, name)
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { house in plans.contains { house.contains(where: $0.covers) } }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { exit in plans.contains { $0.covers(exit.point) } }, "\(name): an entrance in it")
    }

    // MARK: -

    /// Where it stands on the ground.
    private static func feet(of landmark: Map3DLandmarkRegistration) -> [Map3DVertex] {
        [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
    }

    /// A new game begun `east` and `north` metres from it.
    private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: hall.latitude + north / degree,
                                             longitudeDegrees: hall.longitude + east / (degree * cos(hall.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    /// The lowest of `mesh` right over `at` (upright faces are over nothing).
    private static func lowest(of mesh: Map3DMesh, over at: Map3DPoint) -> Float? {
        var lowest: Float?
        for i in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let a = mesh.vertices[Int(mesh.indices[i])], b = mesh.vertices[Int(mesh.indices[i + 1])], c = mesh.vertices[Int(mesh.indices[i + 2])]
            guard min(a.x, b.x, c.x) <= at.x, max(a.x, b.x, c.x) >= at.x, min(a.z, b.z, c.z) <= at.z, max(a.z, b.z, c.z) >= at.z else { continue }
            let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
            guard abs(area) > 1e-4 else { continue }
            let v = ((at.x - a.x) * (c.z - a.z) - (at.z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (at.z - a.z) - (b.z - a.z) * (at.x - a.x)) / area
            guard v >= 0, w >= 0, v + w <= 1 else { continue }
            lowest = min(lowest ?? .infinity, a.y + (b.y - a.y) * v + (c.y - a.y) * w)
        }
        return lowest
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
