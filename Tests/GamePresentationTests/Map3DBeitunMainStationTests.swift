import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2298: the Taichung MRT's Beitun Main, the studio's model: as it
/// was passed; its feet in the ground and its floors out of it wherever the
/// game began; of the real buildings only its own not drawn again; on the
/// ground on the line's rails, bought by itself or with the whole line, with
/// nothing in the trains' room and none of the game's own buildings and
/// platforms in it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budget.)
@MainActor
final class Map3DBeitunMainStationTests: XCTestCase {
    private static let station = Map3DBeitunMainStation.registration

    func testTheModelIsTheStudios() throws {
        let landmark = Self.station
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
        for full in [true, false] {
            let model = landmark.model(full: full), name = full ? "near" : "far"
            XCTAssertEqual(model.indices.count / 3, full ? 5_960 : 2_600, name)
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
            for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()],
                                       [-37.25, 26.78, -81.18, 110.89, 0, 19.95] as [Float]) {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.5 }, name)
        }
    }

    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.station
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var least = Float.infinity, covered = -Float.infinity, cut: Float = 0, rails: [Float] = []
        let model = landmark.model(full: true)
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        let floors = model.vertices.indices.filter { model.vertices[$0].nz > 0.9 && model.vertices[$0].z > landmark.sink - 0.02 && model.vertices[$0].z < landmark.sink + 2 }
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: heights, railways: railways)
            XCTAssertTrue(built.contains(landmark.id), landmark.id)
            let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
            rails.append(place.rails?.drawn ?? -1)
            cut = max(cut, place.share)
            let stood = place.stood(model)
            XCTAssertEqual(stood.vertices.count, model.vertices.count)
            func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
            least = min(least, feet.map(ground).min()!)
            covered = max(covered, floors.map { index in
                let at = stood.vertices[index]
                return builder.drawnGround(x: at.x, z: at.z) - at.y
            }.max()!)
        }
        print("DECISION-2298: feet \(least) m in the ground, the ground \(covered) m over a floor, \(cut) cut away, rails \(rails.min()!)–\(rails.max()!)")
        XCTAssertGreaterThan(least, 0.3, "in the air")
        XCTAssertLessThan(covered, 0.2, "the ground over its floors")
        XCTAssertEqual(cut, 0, "cut away for the trains")
    }

    func testOnTheMap() throws {
        let landmark = Self.station
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, _) = try Map3DStationLandmarksTests.built(round: landmark, world: world,
                                                                heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                                railways: try BundledRealData.railways())
        let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        try checkStreets(landmark, &builder, place, frame, "nothing")
        let (gone, drawn) = try checkBuildings(landmark, &builder, place, frame, "nothing")
        XCTAssertEqual(gone.count, 1, "\(gone)")
        XCTAssertGreaterThan(drawn.count, 10)
    }

    func testBoughtByItself() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        try Self.buyStation(on: session)
        try check(session, "the station alone")
    }

    func testWithTheGreenLine() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: session)
        try check(session, "the Green Line")
        let near = try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: near)
        try check(near, "the Green Line, in a game begun on it")
    }

    func testInTheDemo() async throws {
        // The demo's Green Line begins at Jiushe, the next station: here the
        // real tracks are drawn as they are before anything is bought.
        try check(try await Map3DStudioStationPlacementTests.demo(at: "北屯總站", in: "tmrt", laid: true), "the demo", laid: false)
    }

    /// The way a line runs on past its end into a depot with an approach:
    /// along that, then on from the first real node well past it, as far as
    /// the end's loops need. The same places and answers as Android's
    /// `RealDepotAndQuadConnectionsEnginesTest`.
    func testALineRunsOnAlongAnApproachBeforeTheRealLead() {
        func place(_ x: Double, _ y: Double) -> WorldVector { WorldVector(x: x * 64, y: y * 64) }
        let node = RealLineDepotTrace.Node(24, 120, .surface)
        let real = [place(100, 0), place(150, 5), place(200, 10), place(260, 10), place(300, 20), place(300, 0), place(40, -3), place(90, 4)]
        let trace = RealLineDepotTrace(root: 1, nodes: Array(repeating: node, count: 6), berths: [
            RealLineDepotTrace.Berth(way: 1, nodes: [0, 1, 2, 3, 4]), RealLineDepotTrace.Berth(way: 2, nodes: [0, 1, 2, 3, 5]),
        ]).with(approach: [node, node])
        func runOn(_ least: Double) -> [WorldVector]? {
            RealLineDepotLayout.Traced.runOn(of: trace, real: real, from: place(0, 0), leaving: WorldVector(x: 1, y: 0), least: least * 64)
        }
        XCTAssertEqual(trace.approachNodes, 6..<8)
        XCTAssertEqual(runOn(180), [6, 7, 1, 2].map { real[$0] })
        XCTAssertEqual(runOn(150), [6, 7, 1].map { real[$0] })
        XCTAssertNil(runOn(400), "its first switch stands within the loops")
    }

    private func check(_ session: GameSession, _ name: String, laid: Bool = true) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.station
        var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        print("DECISION-2298 \(name): rails \(place.rails?.drawn ?? -1) share \(place.share) stands \(place.stands)")
        XCTAssertTrue(built.contains(landmark.id), name)
        XCTAssertLessThan(place.share, 0.0001, "\(name): cut away for the trains")
        let rails = try XCTUnwrap(place.rails?.drawn, name)
        XCTAssertGreaterThan(rails, landmark.sink, "\(name): its rails under the street")
        XCTAssertLessThan(rails, landmark.sink + 1.5, "\(name): in the air: the real one is on the ground")
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): in the trains' room")
        }
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        XCTAssertEqual(games.map(\.name), laid ? ["北屯總站"] : [], name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        for platform in snapshot.platforms where games.contains(where: { $0.id == platform.platform.station }) {
            let line = platform.points.map { builder.point($0) }
            let local = [line.first!, line.last!].map { ($0.x - place.centre.x, place.centre.z - $0.z, $0.y - place.ground) }
            print("DECISION-2298 \(name): platform \(platform.structure) \(local)")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")
        try checkStreets(landmark, &builder, place, frame, name)
        _ = try checkBuildings(landmark, &builder, place, frame, name)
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
        print("DECISION-2298 \(name): \(landmark.id): streets under it: \(under) places, \(least) m")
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
        print("DECISION-2298 \(name): \(landmark.id): buildings gone \(gone), drawn \(drawn.count)")
        return (gone, drawn)
    }

    // MARK: -

    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    /// Buys the metro's Beitun Main by itself, as its pin's card does.
    private static func buyStation(on session: GameSession) throws {
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station("北屯總站", in: "tmrt")
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "tmrt")), session.message?.text ?? "")
    }

    /// A new game begun `east` and `north` metres from the station's.
    private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude + north / degree,
                                             longitudeDegrees: station.longitude + east / (degree * cos(station.latitude * .pi / 180))))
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
