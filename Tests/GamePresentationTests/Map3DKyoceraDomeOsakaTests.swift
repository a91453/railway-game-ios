import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1975: the Kobe Maritime Museum and Kyocera Dome Osaka, the
/// studio's models: as they were passed, over the very ground they were
/// surveyed on, their walls down into the ground, no street through them,
/// the real buildings they are made from not drawn again in them and their
/// neighbours kept, the museum clear of Kobe Port Tower; and Kansai's
/// matches and concerts are held at the dome and at Koshien.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DKyoceraDomeOsakaTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything: the
        /// middle of the building's outline.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// Its box, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its highest point, metres east and north of that origin and over
        /// its floor.
        let tip: (east: Float, north: Float, up: Float)
        /// Its floor over the lowest foot of its model.
        let floor: Float
        /// Its windows' colours, near and far.
        let panes: (near: Set<UInt32>, far: Set<UInt32>)
        /// How many real buildings within 250 m are not drawn (its own, and
        /// Kobe Port Tower's by the museum), and at least how many are.
        let gone: Int, stay: Int
    }

    private static let museum = Model(
        landmark: Map3DKobeMaritimeMuseum.registration, latitude: 34.6829164, longitude: 135.1882401, near: 2_994, far: 1_296,
        west: -58.53, east: 56.40, south: -57.02, north: 39.61, tip: (11.27, -57.02, 50.80), floor: 1,
        panes: ([Map3DPalette.slateRoofTile, Map3DPalette.paneSky], [Map3DPalette.slateRoofTile]), gone: 2, stay: 15)
    private static let dome = Model(
        landmark: Map3DKyoceraDomeOsaka.registration, latitude: 34.6693013, longitude: 135.4760929, near: 3_582, far: 1_496,
        west: -103.83, east: 103.84, south: -103.17, north: 103.26, tip: (0, 0, 83), floor: 1.8,
        panes: ([Map3DPalette.paneSky, Map3DPalette.slateRoofTile, Map3DPalette.canopy], [Map3DPalette.canopy]), gone: 1, stay: 100)
    private static let all = [museum, dome]

    /// Every triangle kept, and each model within a centimetre or two of
    /// where the studio measured it: its box and its highest point, the
    /// museum's prow in the south and the dome's crown in the middle. The
    /// museum is registered at the middle of its footprint, 8.8 m from the
    /// studio's origin, and stands where it would at that origin.
    func testTheyStandAsSurveyed() throws {
        for item in Self.all {
            let landmark = item.landmark, shift = try Self.shift(item)
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "kansai")
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: 0.02, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: 0.02, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: 0.02, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: 0.02, name)
                let tip = try XCTUnwrap(model.vertices.max { $0.z < $1.z })
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: 0.02, name)
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: 0.02, name)
                XCTAssertEqual(tip.z - item.floor, item.tip.up, accuracy: 0.011, name)
            }
        }
    }

    /// Their windows are glass, all upright, lit after dark; nothing else
    /// is, not the dome's sloping roof glass.
    func testOnlyTheirWindowsAreGlass() {
        for item in Self.all {
            for full in [true, false] {
                let panes = item.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 }, item.landmark.id)
                XCTAssertEqual(Set(panes.map(\.color)), full ? item.panes.near : item.panes.far, "\(item.landmark.id) \(full)")
            }
        }
    }

    /// Kansai's ground is the same wherever a game on its map begins (one
    /// anchor, unlike Taiwan's): from each of the map's beginnings every
    /// foot goes on down into the ground as the map draws it, levelled
    /// (decision 737) and let down to its water. The museum's porch is
    /// paved clear of the park's green, which is drawn over the ground, and
    /// the ground reaches nowhere near the top of the dome's foot wall.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        for item in Self.all {
            let landmark = item.landmark, near = landmark.model(full: true)
            let feet = [near, landmark.model(full: false)].flatMap { $0.vertices.filter { $0.z < 0.05 } }
            XCTAssertGreaterThan(feet.count, 100)
            let paving = Self.spots(of: near) { $0.z < item.floor + 0.2 }
            var seen = Set<[Float]>()
            for start in ground.layout.starts.indices {
                var (builder, centre) = try Self.scene(ground, item, start: start)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                XCTAssertNil(footing.plinth)
                func under(_ v: Map3DVertex) -> Float { builder.drawnGround(x: centre.x + v.x, z: centre.z - v.y) - footing.ground - v.z }
                let least = feet.map(under).min() ?? 0, most = feet.map(under).max() ?? 0
                XCTAssertGreaterThan(least, 0.25, "\(landmark.id) in the air")
                let over = paving.map(under).max()
                if seen.insert([least, most, over ?? 0]).inserted {
                    print("DECISION-1975 \(landmark.id) from \(start): its feet \(least) to \(most) m in the ground, the ground \(over ?? .nan) m over its paving")
                }
                if landmark.id == Self.museum.landmark.id {
                    XCTAssertGreaterThan(paving.count, 200, "its porch")
                    XCTAssertLessThan(try XCTUnwrap(over) + Map3DScene.Builder.lift(of: .park), -0.05, "the park's green over its porch")
                } else {
                    XCTAssertLessThan(most, item.floor + 1, "the ground up its foot wall, 5.2 m high")
                }
            }
        }
    }

    /// No street through either; their own outlines not drawn again and
    /// nothing else taken from beside them (by the museum, Kobe Port
    /// Tower's outline is under its own model).
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        for item in Self.all {
            let landmark = item.landmark, near = landmark.model(full: true), id = landmark.id
            var (builder, _) = try Self.scene(ground, item, start: 0)
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var clear = Float.infinity, streets = 0
            for road in map.roads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = SIMD2(Float(a.x), -Float(a.z)), to = SIMD2(Float(b.x), -Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, Map3DPoint(from.x, 0, -from.y), Map3DPoint(to.x, 0, -to.y)) < 250 else { continue }
                    streets += 1
                    clear = min(clear, Self.distance(from, to, to: near) - half)
                }
            }
            XCTAssertGreaterThan(streets, 20, "the streets round it")
            XCTAssertGreaterThan(clear, 1, "\(id) on a street")

            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            let placed = Self.triangles(builder)
            let points = Set([near, landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
            var gone: [Map3DPoint] = [], stays = 0
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 250 else { continue }
                // Drawn by the scene itself, one at a time.
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    gone.append(middle)
                    continue
                }
                stays += 1
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id) in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1975 \(id): a street's edge \(clear) m away; not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays) drawn within 250 m")
            XCTAssertEqual(gone.count, item.gone, "\(id): its own outline and no neighbour's")
            XCTAssertGreaterThan(stays, item.stay, id)
        }
    }

    /// Kobe Port Tower stands 142 m west of the museum, 70 m between them.
    func testTheMuseumIsClearOfThePortTower() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let tower = Map3DKobePortTower.registration, museum = Self.museum.landmark
        let there = frame.worldPosition(latitude: tower.latitude, longitude: tower.longitude)
        let here = frame.worldPosition(latitude: museum.latitude, longitude: museum.longitude)
        let east = Float((there.x - here.x) / metre), north = Float(-(there.y - here.y) / metre)
        let least = museum.model(full: true).vertices.map { hypot($0.x - east, $0.y - north) }.min() ?? 0
        XCTAssertEqual(least - 13.05, 71.6, accuracy: 1, "from the tower's round base to the museum")
    }

    /// The Osaka Loop Line on its viaduct and Hanshin's Namba Line under the
    /// streets, both bought, pass the dome and it still stands.
    @MainActor
    func testTheDomeStandsWithItsLinesBought() throws {
        let session = try KansaiRailwaysTests.kansai()
        _ = try SharedStationLayoutTests.buy(["jrwest:O", "hanshin:HSN"], on: session)
        let dome = Self.dome.landmark
        let (builder, built) = try Map3DStationLandmarksTests.built(round: dome, world: session.world, heights: session.heights,
                                                                    railways: session.railways)
        XCTAssertTrue(built.contains(dome.id), "\(built.sorted())")
        XCTAssertFalse(builder.state.track.trackLines.isEmpty, "the lines' track laid round it")
    }

    /// Kansai's two venues, the dome (`jp01`) and Koshien (`jp02`), are
    /// where their models stand. With Hanshin's Main and Namba Lines bought
    /// each has the station at its gate, and big crowds are drawn to both
    /// by their seats, 55 to 47; with the Main Line alone, all to Koshien.
    @MainActor
    func testMatchesAndConcertsTakeTurnsAtTheDomeAndKoshien() throws {
        for (id, landmark, name) in [("jp01", Self.dome.landmark, "京瓷巨蛋大阪"), ("jp02", Map3DHanshinKoshienStadium.registration, "阪神甲子園球場")] {
            let venue = try XCTUnwrap(EventVenueCatalog.venue(id))
            // The middles of the outline and of the model, 2 m at most apart.
            XCTAssertEqual(venue.latitude, landmark.latitude, accuracy: 0.000_02, id)
            XCTAssertEqual(venue.longitude, landmark.longitude, accuracy: 0.000_02, id)
            XCTAssertEqual(venue.title(in: .traditionalChinese), name)
        }

        let session = try KansaiRailwaysTests.kansai()
        func drawn() throws -> [String: Int] {
            let schedule = try XCTUnwrap(session.world.demandEvents)
            XCTAssertEqual(schedule.venues.map(\.id), ["jp01", "jp02"])
            return Dictionary(grouping: (0..<1_000).compactMap { session.world.drawEventVenue(schedule, kind: .crowdSurge, draw: $0)?.venue.id },
                              by: { $0 }).mapValues(\.count)
        }
        XCTAssertEqual(try drawn(), [:], "no line reaches either yet")
        _ = try SharedStationLayoutTests.buy(["hanshin:HS"], on: session)
        XCTAssertEqual(try drawn(), ["jp02": 1_000])
        _ = try SharedStationLayoutTests.buy(["hanshin:HSN"], on: session)
        let gates = try XCTUnwrap(session.world.demandEvents).venues.map { venue in
            session.world.eventVenueStation(venue).flatMap { session.world.station(id: $0)?.name }
        }
        XCTAssertEqual(gates, ["巨蛋前", "甲子園"])
        let both = try drawn()
        XCTAssertEqual(both.values.reduce(0, +), 1_000)
        XCTAssertEqual(Double(both["jp02"] ?? 0), 461, accuracy: 60, "\(both)")
    }

    /// From the studio's origin to where it is registered, in the game's
    /// own metres.
    private static func shift(_ item: Model) throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
        let to = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The scene round it, its middle at the scene's, in a game begun at
    /// the map's `start`th place, its ground as the map draws it.
    private static func scene(_ ground: OverseasGround, _ item: Model, start: Int) throws -> (Map3DScene.Builder, Map3DPoint) {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.levelGround(under: world.railwaySnapshot())
        return (builder, builder.point(x: at.x, y: at.y, height: 0))
    }

    /// The level triangles of `model` that hold only corners `where`, a
    /// point every metre or so of them.
    private static func spots(of model: LandmarkMesh, where holds: (Map3DVertex) -> Bool) -> [Map3DVertex] {
        var spots: [Map3DVertex] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
            guard a.nz > 0.9, holds(a), holds(b), holds(c) else { continue }
            let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) {
                    let u = Float(i) / Float(steps), v = Float(j) / Float(steps)
                    var spot = a
                    spot.x += (b.x - a.x) * u + (c.x - a.x) * v
                    spot.y += (b.y - a.y) * u + (c.y - a.y) * v
                    spot.z += (b.z - a.z) * u + (c.z - a.z) * v
                    spots.append(spot)
                }
            }
        }
        return spots
    }

    /// How far the stretch of road from `a` to `b` is from the plan of
    /// `model`, nothing where it runs through it; a stretch with nothing of
    /// it within 20 m is infinitely far.
    private static func distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>, to model: LandmarkMesh) -> Float {
        let from = Map3DPoint(a.x, 0, -a.y), to = Map3DPoint(b.x, 0, -b.y)
        var least = Float.infinity
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { SIMD2($0.x, $0.y) }
            let low = pointwiseMin(pointwiseMin(corners[0], corners[1]), corners[2]) - 20, high = pointwiseMax(pointwiseMax(corners[0], corners[1]), corners[2]) + 20
            guard min(a.x, b.x) < high.x, max(a.x, b.x) > low.x, min(a.y, b.y) < high.y, max(a.y, b.y) > low.y else { continue }
            let ring = corners.map { Map3DPoint($0.x, 0, -$0.y) }
            if inside(a.x, a.y, ring) { return 0 }
            for k in 0..<3 {
                let c = corners[k], d = corners[(k + 1) % 3]
                if crosses(a, b, c, d) { return 0 }
                least = min(least, Map3DScene.Builder.distance(ring[k], from, to),
                            Map3DScene.Builder.distance(from, ring[k], ring[(k + 1) % 3]), Map3DScene.Builder.distance(to, ring[k], ring[(k + 1) % 3]))
            }
        }
        return least
    }

    private static func crosses(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) -> Bool {
        func side(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ r: SIMD2<Float>) -> Bool { (q.x - p.x) * (r.y - p.y) > (q.y - p.y) * (r.x - p.x) }
        return side(a, b, c) != side(a, b, d) && side(c, d, a) != side(c, d, b)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (-a.z > y) != (-b.z > y) {
            if x < (b.x - a.x) * (y + a.z) / (a.z - b.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
