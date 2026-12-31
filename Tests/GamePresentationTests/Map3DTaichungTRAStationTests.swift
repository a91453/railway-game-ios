import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2293: TRA Taichung's 2016 elevated station, the studio's model:
/// as it was passed; its feet in the ground and its floors out of it
/// wherever the game began; of the real buildings only its own not drawn
/// again, and no street under it lower than a bus; whole over the real
/// tracks, over the station bought by itself and over the demo's lines, with
/// none of the game's own buildings and platforms in it, and the 1917 station
/// beside it where it was.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DTaichungTRAStationTests: XCTestCase {
    private static let station = Map3DTaichungTRAStation.registration
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// The studio's 0, the street, over the model's foot.
    private static let floor: Float = 3.2

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only its upright panes are
    /// glass.
    func testTheModelIsTheStudios() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == Self.station.id }.count, 1)
        for (full, triangles) in [(true, 9_668), (false, 4_194)] {
            let model = Self.station.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Self.station.palette))
            XCTAssertTrue(model.vertices.allSatisfy { $0.z > Self.floor - 0.02 || $0.color == Map3DPalette.concrete }, "its feet")
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
            let found = [east.min(), east.max(), north.min(), north.max(), up.min(), up.max()]
            for (found, wanted) in zip(found, [-150.6, 175.77, -110.53, 67.2, 0, 40.65] as [Float]) {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02)
            }
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
            XCTAssertFalse(glass.isEmpty)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 })
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart: every foot goes
    /// on down into the ground, no floor or paving is under it, and nothing
    /// of it is in the way of the trains on the real tracks.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var least = Float.infinity, covered = -Float.infinity, cut: Float = 0, rails: [Float] = [], moved: [Float] = []
        for step in 0..<16 {
            let world = try Self.world(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.station, world: world, heights: heights, railways: railways)
            XCTAssertTrue(built.contains(Self.station.id))
            let place = builder.stationLandmarkPlace(Self.station, snapshot: world.railwaySnapshot(), frame: frame)
            rails.append(try XCTUnwrap(place.rails).drawn)
            moved.append(try Self.moved(place, builder, frame))
            cut = max(cut, place.share)
            func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.ground }
            least = min(least, Self.feet.map(ground).min()!)
            covered = max(covered, Self.floors.map { ground($0) - $0.z }.max()!)
        }
        print("DECISION-2293 feet \(least) m in the ground, the ground \(covered) m over a floor, \(cut) cut away, rails \(rails.min()!)–\(rails.max()!), moved \(moved.max()!)")
        XCTAssertGreaterThan(least, 0.5, "in the air")
        XCTAssertLessThan(covered, 0.15, "the ground over its floors")
        XCTAssertLessThan(cut, 0.03, "cut away for the trains")
    }

    /// Of the map's buildings only its own are not drawn again: the station
    /// (OpenStreetMap's way 442234244), the third platform's strip, the
    /// passage to the bus station and the hut by its steps. None of the others
    /// is under anything of it, the one 5 m south-east of it among those drawn;
    /// and the streets that run under it have no part of it lower than 4.5 m
    /// over them. The shopping centre on Fuxing Road, a landmark of its own
    /// 190 m to the south-east (decision 2492), is not drawn either.
    func testOnTheMap() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.station, world: world,
                                                               heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                                               railways: try BundledRealData.railways())
        let place = builder.stationLandmarkPlace(Self.station, snapshot: world.railwaySnapshot(), frame: frame)
        try checkStreets(&builder, place, frame, "nothing")
        let (gone, drawn) = try checkBuildings(&builder, place, frame, "nothing")
        let own: [SIMD2<Float>] = [.init(1.2, -6.4), .init(-139.5, -74.0), .init(-32.2, 53.3), .init(-85.0, 22.4)]
        let mall = SIMD2<Float>(103.9, -148.0)
        XCTAssertEqual(gone.count, own.count + 1, "\(gone)")
        for middle in own + [mall] { XCTAssertTrue(gone.contains { hypot($0.x - middle.x, $0.y - middle.y) < 1 }, "\(middle)") }
        XCTAssertTrue(drawn.contains { hypot($0.x - 137.9, $0.y + 0.9) < 1 }, "the building south-east of it")
        XCTAssertGreaterThan(drawn.count, 20)
    }

    private func checkStreets(_ builder: inout Map3DScene.Builder, _ place: Map3DScene.Builder.StationLandmarkPlace, _ frame: RealWorldFrame, _ name: String) throws {
        let stood = [true, false].map { place.stood(Self.station.model(full: $0)) }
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
        print("DECISION-2293 \(name): streets under it: \(under) places, \(least) m")
        XCTAssertGreaterThan(under, 50, name)
        XCTAssertGreaterThan(least, 4.5, "\(name): a street through it")
    }

    /// The middles of the map's buildings within 350 m of its origin that are
    /// not drawn beside it, and of those that are: each clear of it.
    private func checkBuildings(_ builder: inout Map3DScene.Builder, _ place: Map3DScene.Builder.StationLandmarkPlace, _ frame: RealWorldFrame,
                                _ name: String) throws -> (gone: [SIMD2<Float>], drawn: [SIMD2<Float>]) {
        let spot = frame.worldPosition(latitude: Self.station.latitude, longitude: Self.station.longitude)
        let origin = builder.point(x: spot.x, y: spot.y, height: 0)
        func local(_ p: Map3DPoint) -> SIMD2<Float> { SIMD2(p.x - origin.x, origin.z - p.z) }
        let points = Set([true, false].flatMap { place.stood(Self.station.model(full: $0)).vertices }.map { local($0.position) })
        let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [SIMD2<Float>] = [], drawn: [SIMD2<Float>] = []
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { local(builder.point(x: $0.x, y: $0.y, height: 0)) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 350, abs(middle.y) < 350 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if triangles(alone) == placed {
                gone.append(middle)
            } else {
                drawn.append(middle)
                XCTAssertFalse(points.contains { Self.inside($0, ring) }, "\(name): the building round \(middle) stands in it")
            }
        }
        print("DECISION-2293 \(name): buildings gone \(gone), drawn \(drawn.count)")
        return (gone, drawn)
    }

    /// Before anything is bought, with the station bought by itself, and with
    /// the demo's lines laid there (the TRA's main line is not on sale): it stands on the rails, clear of the
    /// trains, nothing of the game's own station in it, and the 1917 station
    /// stands beside it as it did.
    func testItStandsOverTheLineAndTheStation() async throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let (alone, _) = try DemoRealLinesTrackReportTests.game(at: "臺中", in: "tra_sched", half: 4_000)
        alone.news.isDemo = false
        alone.selectTool(.network)
        alone.setNetworkMode(.platform)
        let real = try BundledRealData.station("臺中", in: "tra_sched")
        let pin = try XCTUnwrap(alone.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: alone.world)))
        XCTAssertTrue(alone.buyRealStation(alone.realStationOffer(for: pin, system: "tra_sched")), alone.message?.text ?? "")
        let demo = try await Map3DStudioStationPlacementTests.demo(at: "臺中", in: "tra_sched", laid: true)
        for (name, world) in [("nothing", try Self.world(east: 0, north: 0)), ("the station alone", alone.world), ("the demo", demo.world)] {
            let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Map3DStationLandmarksTests.built(round: Self.station, world: world, heights: heights, railways: railways)
            let place = builder.stationLandmarkPlace(Self.station, snapshot: snapshot, frame: frame)
            print("DECISION-2293 \(name): rails \(place.rails?.drawn ?? -1) share \(place.share) moved \(try Self.moved(place, builder, frame)) stands \(place.stands)")
            XCTAssertTrue(built.contains(Self.station.id), name)
            XCTAssertLessThan(place.share, 0.03, "\(name): cut away for the trains")
            for full in [true, false] {
                XCTAssertEqual(place.room.intrusion(of: place.mesh(Self.station.model(full: full))), 0, accuracy: 0.05, "\(name): in the trains' room")
            }
            let games = world.stations.filter { station in
                !station.isDepot && snapshot.platforms.contains { platform in
                    platform.platform.station == station.id && platform.points.contains { let p = builder.point($0); return hypot(p.x, p.z) < 150 }
                }
            }
            XCTAssertEqual(games.count, name == "nothing" ? 0 : 1, "\(name): \(games.map(\.name))")
            for station in games {
                XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
                XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
            }
            XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")

            if name != "nothing" {
                try checkStreets(&builder, place, frame, name)
                _ = try checkBuildings(&builder, place, frame, name)
            }

            // The 1917 station: whole, where OpenStreetMap has it, and clear of
            // the new one.
            let old = try XCTUnwrap(builder.addStationExterior(.batch1(.taichungTRA), snapshot: snapshot, frame: frame), "\(name): the 1917 station")
            XCTAssertGreaterThan(old.kept.near, 0.999, name)
            XCTAssertGreaterThan(old.kept.far, 0.999, name)
            let ring = old.outlines[0], new = place.stood(Self.station.model(full: true))
            let apart = new.vertices.map { Map3DStationExterior.distance(from: $0.position, to: ring) }.min()!
            print("DECISION-2293 \(name): \(apart) m from the 1917 station")
            XCTAssertGreaterThan(apart, 10, name)
        }
    }

    /// On rails lower than 10.2 m over its foot its deck would leave the bus
    /// lanes no room, and it is not drawn.
    func testNotOnLowRails() throws {
        let world = try Self.world(east: 0, north: 0), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Self.station, world: world,
                                                               heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        let ground = builder.stationLandmarkPlace(Self.station, snapshot: nil, frame: frame)
        XCTAssertNil(ground.rails)
        for (height, stands) in [(11.9, true), (10.25, true), (10.1, false), (8.0, false)] as [(Float, Bool)] {
            // Along the viaduct, beside its middle.
            let way = Map3DPoint(0.9062, 0, -0.4229)
            builder.state.realTrains.realTrackLines = [([-300, 300] as [Float]).map { let p = ground.centre + way * $0; return Map3DPoint(p.x, ground.ground + height, p.z) }]
            builder.state.landmarks.stationPlaces.removeAll()
            let place = builder.stationLandmarkPlace(Self.station, snapshot: nil, frame: frame)
            XCTAssertEqual(try XCTUnwrap(place.rails).drawn, height, accuracy: 0.05)
            XCTAssertEqual(place.rails.map { $0.drawn >= 10.2 }, stands, "\(height)")
            if !stands { XCTAssertFalse(place.stands, "\(height)") }
        }
    }

    // MARK: -

    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    /// Where it stands on the ground.
    private static let feet: [Map3DVertex] = [true, false].flatMap { station.model(full: $0).vertices.filter { $0.z < 0.01 } }

    /// Its floors and paving near the ground.
    private static let floors: [Map3DVertex] = station.model(full: true).vertices.filter { $0.nz > 0.9 && $0.z > floor - 0.02 && $0.z < floor + 2 }

    /// How far it was moved across the tracks, metres.
    private static func moved(_ place: Map3DScene.Builder.StationLandmarkPlace, _ builder: Map3DScene.Builder, _ frame: RealWorldFrame) throws -> Float {
        let spot = frame.worldPosition(latitude: station.latitude, longitude: station.longitude), origin = builder.point(x: spot.x, y: spot.y, height: 0)
        return hypot(place.centre.x - origin.x, place.centre.z - origin.z)
    }

    /// A new game begun `east` and `north` metres from it.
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
