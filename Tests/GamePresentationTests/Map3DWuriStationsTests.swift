import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2295: Taiwan Railway's Wuri on the ground and the Taichung
/// MRT's over it 250 m to the east, the studio's two models: as they were
/// passed; their feet in the ground and their floors out of it wherever the
/// game began; of the real buildings only their own not drawn again; each on
/// its own line's rails, whichever of the two is bought, with none of the
/// game's own buildings and platforms in either, and out of the streets.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DWuriStationsTests: XCTestCase {
    private static let tra = Map3DWuriTRAStation.registration
    private static let mrt = Map3DWuriMRTStation.registration

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright panes are
    /// glass.
    func testTheModelsAreTheStudios() throws {
        for (landmark, counts, box, panes) in [
            (Self.tra, (5_484, 1_980), [-152.24, 116.90, -26.16, 25.91, 0, 8.44], [Map3DPalette.paneSky]),
            (Self.mrt, (5_980, 2_480), [-46.04, 42.48, -92.81, 46.62, 0, 32.49], [Map3DPalette.bridge, Map3DPalette.paneSky, Map3DPalette.patinaGreen]),
        ] as [(Map3DLandmarkRegistration, (Int, Int), [Float], [UInt32])] {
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
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && panes.contains($0.color) && abs($0.nz) < 0.5 }, name)
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, no floor is under it,
    /// each stands on its own line's rails and little of it is in the trains'
    /// way.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for landmark in [Self.tra, Self.mrt] {
            var least = Float.infinity, covered = -Float.infinity, cut: Float = 0, rails: [Float] = [], moved: Float = 0
            let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
            let floors = landmark.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > landmark.sink - 0.02 && $0.z < landmark.sink + 2 }
            for step in 0..<16 {
                let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
                let frame = try XCTUnwrap(RealWorldFrame(world: world))
                var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: heights, railways: railways)
                XCTAssertTrue(built.contains(landmark.id), landmark.id)
                let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
                rails.append(try XCTUnwrap(place.rails, landmark.id).drawn)
                cut = max(cut, place.share)
                moved = max(moved, try Self.moved(landmark, place, builder, frame))
                func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
                least = min(least, feet.map(ground).min()!)
                covered = max(covered, floors.map { ground($0) - $0.z }.max()!)
            }
            print("DECISION-2295 \(landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, \(cut) cut away, rails \(rails.min()!)–\(rails.max()!), moved \(moved)")
            XCTAssertGreaterThan(least, 0.3, "\(landmark.id) in the air")
            // Measured: 0.16 m over the ledge behind Exit 2's tower at 4 of
            // the 16, no door's; over nothing of TRA's.
            XCTAssertLessThan(covered, 0.2, "the ground over \(landmark.id)'s floors")
            XCTAssertEqual(cut, 0, "\(landmark.id) cut away for the trains")
        }
    }

    /// Of the map's buildings only their own are not drawn again, and none of
    /// the others is under anything of them; and the streets have no part of
    /// either lower than 4.5 m over them.
    func testOnTheMap() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        // TRA's house and platform; the MRT's hall, its tower and Exit 1's
        // hall with the bridge to it; from each one's own origin.
        let own: [String: [SIMD2<Float>]] = [
            Self.tra.id: [.init(5.9, 4.3), .init(7.4, -19.3), .init(248.3, -0.6)],
            Self.mrt.id: [.init(-5.2, -2.0), .init(29.3, 27.6), .init(14.0, -52.9), .init(-247.6, 2.9), .init(-246.1, -20.7)],
        ]
        for landmark in [Self.tra, Self.mrt] {
            var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world,
                                                                    heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                    railways: try BundledRealData.railways())
            let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
            try checkStreets(landmark, &builder, place, frame, "nothing")
            let (gone, drawn) = try checkBuildings(landmark, &builder, place, frame, "nothing")
            let wanted = own[landmark.id] ?? []
            XCTAssertEqual(gone.count, wanted.count, "\(landmark.id): \(gone)")
            for middle in wanted { XCTAssertTrue(gone.contains { hypot($0.x - middle.x, $0.y - middle.y) < 1 }, "\(landmark.id): \(middle)") }
            XCTAssertGreaterThan(drawn.count, 20, landmark.id)
        }
    }

    /// With each station bought by itself, with the Green Line, with that
    /// and TRA's station, and with the demo's TRA (its main line is not on
    /// sale): each on its own rails and clear of the trains, nothing of the
    /// game's own stations in it.
    func testTheyStandOverTheirLinesAndStations() async throws {
        for (name, lines, stations) in [
            ("TRA's station alone", [], ["tra_sched"]), ("the MRT's station alone", [], ["tmrt"]),
            ("the Green Line", ["tmrt:TG"], []), ("the Green Line and TRA's station", ["tmrt:TG"], ["tra_sched"]),
        ] as [(String, [String], [String])] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(lines, on: session)
            for system in stations { try Self.buyWuri(system, on: session) }
            try check(session, name, tra: stations.contains("tra_sched"), mrt: !lines.isEmpty || stations.contains("tmrt"))
        }
        try check(try await Map3DStudioStationPlacementTests.demo(at: "烏日", in: "tra_sched", laid: true), "the demo", tra: true, mrt: true)
    }

    private func check(_ session: GameSession, _ name: String, tra: Bool, mrt: Bool) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        for (landmark, bought) in [(Self.tra, tra), (Self.mrt, mrt)] {
            let what = "\(name): \(landmark.id)"
            var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            print("DECISION-2295 \(what): rails \(place.rails?.drawn ?? -1) share \(place.share) moved \(try Self.moved(landmark, place, builder, frame)) stands \(place.stands)")
            XCTAssertTrue(built.contains(landmark.id), what)
            XCTAssertLessThan(place.share, 0.01, "\(what): cut away for the trains")
            let rails = try XCTUnwrap(place.rails, what).drawn
            if landmark.id == Self.tra.id { XCTAssertLessThan(rails, 4, "\(what): on the MRT's rails") } else { XCTAssertGreaterThan(rails, 8, "\(what): on TRA's rails") }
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
            try checkStreets(landmark, &builder, place, frame, name)
            _ = try checkBuildings(landmark, &builder, place, frame, name)
        }
    }

    private func checkStreets(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder, _ place: Map3DScene.Builder.StationLandmarkPlace,
                              _ frame: RealWorldFrame, _ name: String) throws {
        let stood = [true, false].map { place.stood(landmark.model(full: $0)) }
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        var under = 0, least = Float.infinity
        for road in Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                for step in 0..<steps {
                    let t = Float(step) / Float(steps)
                    let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                    guard abs(at.x - place.centre.x) < 180, abs(at.z - place.centre.z) < 115,
                          let lowest = stood.compactMap({ Self.lowest(of: $0, over: at) }).min() else { continue }
                    under += 1
                    least = min(least, lowest - builder.drawnGround(x: at.x, z: at.z))
                }
            }
        }
        print("DECISION-2295 \(name): \(landmark.id): streets under it: \(under) places, \(least) m")
        XCTAssertGreaterThan(least, 4.5, "\(name): \(landmark.id): a street through it")
    }

    /// The middles of the map's buildings within 250 m of its origin that are
    /// not drawn beside it, and of those that are: each clear of it.
    private func checkBuildings(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder, _ place: Map3DScene.Builder.StationLandmarkPlace,
                                _ frame: RealWorldFrame, _ name: String) throws -> (gone: [SIMD2<Float>], drawn: [SIMD2<Float>]) {
        let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let origin = builder.point(x: spot.x, y: spot.y, height: 0)
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - origin.x, origin.z - p.z) }
        let points = Set([true, false].flatMap { place.stood(landmark.model(full: $0)).vertices }.map { local($0.position) })
        let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [SIMD2<Float>] = [], drawn: [SIMD2<Float>] = []
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { local(builder.point(x: $0.x, y: $0.y, height: 0)) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 250, abs(middle.y) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if triangles(alone) == placed {
                gone.append(middle)
            } else {
                drawn.append(middle)
                XCTAssertFalse(points.contains { Self.inside($0, ring) }, "\(name): the building round \(middle) stands in \(landmark.id)")
            }
        }
        print("DECISION-2295 \(name): \(landmark.id): buildings gone \(gone), drawn \(drawn.count)")
        return (gone, drawn)
    }

    // MARK: -

    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    /// Buys `system`'s Wuri by itself, as its pin's card does.
    private static func buyWuri(_ system: String, on session: GameSession) throws {
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station("烏日", in: system)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
    }

    /// How far it was moved across the tracks, metres.
    private static func moved(_ landmark: Map3DLandmarkRegistration, _ place: Map3DScene.Builder.StationLandmarkPlace, _ builder: Map3DScene.Builder,
                              _ frame: RealWorldFrame) throws -> Float {
        let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: spot.x, y: spot.y, height: 0)
        return hypot(place.centre.x - origin.x, place.centre.z - origin.z)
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

    /// The lowest of `mesh` right over `at` that is over the street (upright
    /// faces are over nothing).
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

    private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }
}
