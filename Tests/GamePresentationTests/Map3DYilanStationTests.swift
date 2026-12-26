import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2222: Yilan Station and the Diu Diu Dang Forest across the
/// street, the studio's model: as it was passed, its paving on the ground
/// and every foot down into it wherever the game began, no street through
/// it, of the real buildings only its own not drawn again, and over the
/// station's tracks and platforms before and after they are bought, its
/// footbridge clear of the trains.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DYilanStationTests: XCTestCase {
    private static let landmark = Map3DYilanStation.registration
    /// The studio's 0 (the square before the station) over the model's foot.
    private static let square: Float = 2
    /// The underside of the footbridge over the studio's 0.
    private static let bridge: Float = 6.8
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Every triangle kept, near and far in one box, a centimetre or two
    /// from where the studio measured it; only its upright panes are glass.
    func testTheModelIsTheStudios() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        XCTAssertEqual(Set(landmark.palette).count, 16, "the studio's sixteen materials keep apart")
        for (full, triangles) in [(true, 5_470), (false, 2_390)] {
            let model = landmark.model(full: full), name = "\(full)"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), name)
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map { $0.z - Self.square }
            for (found, wanted) in [(east.min(), -99.09), (east.max(), 99.09), (north.min(), -34.29), (north.max(), 34.25),
                                    (up.min(), -2), (up.max(), 14.40)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 }, name)
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began: at every one of 64 beginnings, 8 m apart, as
    /// the map draws it, levelled, every foot of the model goes on down into
    /// it, and neither it nor the park drawn on it covers any of the paving.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark
        let models = [landmark.model(full: true), landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        XCTAssertGreaterThan(feet.count, 200)
        let paving = models.flatMap(Self.paving)
        XCTAssertGreaterThan(paving.count, 2_000)
        var least = Float.infinity, over = -Float.infinity, shown = Float(0)
        for step in 0..<64 {
            var (builder, frame) = try Self.scene(east: Double(step % 8) * 8, north: Double(step / 8) * 8)
            let place = builder.stationLandmarkPlace(landmark, snapshot: nil, frame: frame)
            XCTAssertTrue(place.stands)
            XCTAssertTrue(place.plinths.isEmpty)
            for foot in feet {
                least = min(least, builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - place.ground)
            }
            for spot in paving {
                let clear = place.ground + spot.z - builder.drawnGround(x: place.centre.x + spot.x, z: place.centre.z - spot.y)
                over = max(over, -clear)
                shown = max(shown, clear)
            }
        }
        let park = Map3DScene.Builder.lift(of: .park)
        print("DECISION-2222 its feet at least \(least) m in the ground, its paving \(-over) to \(shown) m over it")
        XCTAssertGreaterThan(least, 1, "in the air")
        // The park the map draws under the steel trees lies over the ground.
        XCTAssertLessThan(over + park, -0.02, "the park over its paving")
        XCTAssertLessThan(shown, 1.2, "its square a storey over the street")
    }

    /// Of the map's buildings only its own are not drawn again, none of the
    /// others is under anything of it, and no street runs through it.
    func testOnTheMap() throws {
        let landmark = Self.landmark
        var (builder, frame) = try Self.scene(east: 0, north: 0)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        let near = landmark.model(full: true)
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets: [(clear: Float, what: String)] = []
        for road in map.groundRoads {
            let half = road.kind.width(ramp: road.isRamp) / 2
            var least = Float.infinity
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                least = min(least, Self.distance(SIMD2(Float(a.x), -Float(a.z)), SIMD2(Float(b.x), -Float(b.z)), to: near) - half)
            }
            if least < 20 { streets.append((least, "\(road.kind)")) }
        }
        print("DECISION-2222 streets \(streets.sorted { $0.clear < $1.clear }.map { "\($0.what) \($0.clear)" })")
        let points = Set([near, landmark.model(full: false)].flatMap(\.vertices).map { SIMD2($0.x, $0.y) })
        let covers = Set(map.areas.filter { area in
            area.rings.first.map { ring in points.contains { Self.inside($0, ring.map { SIMD2(Float($0.x), -Float($0.z)) }) } } ?? false
        }.map(\.cover))
        print("DECISION-2222 on \(covers)")

        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [(middle: SIMD2<Float>, area: Float)] = [], drawn = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < 250, abs(middle.y) < 200 else { continue }
            let area = abs(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(Float(0)) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else { gone.append((middle, area)); continue }
            drawn += 1
            let inside = points.filter { Self.inside($0, ring) }
            if !inside.isEmpty { print("DECISION-2222 neighbour at \(middle), \(area) m²: \(inside.count) corners in it") }
            XCTAssertTrue(inside.isEmpty, "in the building at \(middle)")
        }
        print("DECISION-2222 not drawn \(gone), \(drawn) drawn")
        // Its station, the forest's canopy, the gallery and the roofs of the
        // two platforms (``Map3DLandmarkRegistration/replaces``).
        XCTAssertEqual(gone.count, 5)
        for own in [SIMD2<Float>(37.3, 7.7), SIMD2(-65.5, 11.6), SIMD2(-77.8, -16)] + landmark.replaces.map({ SIMD2($0.east, $0.north) }) {
            XCTAssertTrue(gone.contains { abs($0.middle.x - own.x) < 3 && abs($0.middle.y - own.y) < 3 }, "the building at \(own) stays")
        }
        XCTAssertGreaterThan(drawn, 90)
    }

    /// With the real lines drawn and nothing bought, with the Yilan Line
    /// bought, and with the station bought by itself: it stands where it was
    /// surveyed, on the ground; nothing of it is cut away for the
    /// game's trains and platforms (a strip under the footbridge for the real
    /// ones, whose rails are higher), and every foot stays; the game's
    /// platforms stay and its own station building is left out.
    func testItStandsOverTheYilanLine() throws {
        let line = try YilanLineSaleTests.game(at: Self.landmark.latitude, Self.landmark.longitude, rules: .simple)
        try check(line, "before", bought: false)
        line.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let real = try XCTUnwrap(line.buyableRealLines.first { $0.id == RealBranchLine.yilanLine })
        XCTAssertTrue(line.acquireRealLine(line.realLineOffer(for: real)), line.message?.text ?? "")
        try check(line, "the Yilan Line", bought: true)
    }

    func testItStandsOverTheBoughtStation() throws {
        let real = try BundledRealData.station("宜蘭", in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(real.anchor))
        try world.mapGround()
        world.setUnlimitedFunds(true)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "tra_sched")), session.message?.text ?? "")
        try check(session, "the station alone", bought: true)
    }

    private func check(_ session: GameSession, _ name: String, bought: Bool) throws {
        let landmark = Self.landmark, world = session.world, snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        XCTAssertNil(place.rails, "\(name): not lifted onto them")
        XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "\(name): moved")
        // The tracks beside it: how far their middles run from its origin
        // along the footbridge, and the room under it over their rails.
        var lanes: [(at: SIMD2<Float>, under: Float)] = []
        let soffit = place.ground + Self.square + Self.bridge
        for stretch in place.room.stretches where stretch.half == Map3DScene.Builder.stationCarHalf {
            let a = SIMD2(stretch.a.x - place.centre.x, place.centre.z - stretch.a.z), b = SIMD2(stretch.b.x - place.centre.x, place.centre.z - stretch.b.z)
            // Where it crosses the bridge's middle line.
            let c = SIMD2<Float>(53, -13), d = SIMD2<Float>(99, -34)
            let r = b - a, s = d - c, cross = r.x * s.y - r.y * s.x
            guard abs(cross) > 1e-3 else { continue }
            let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / cross, u = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / cross
            guard (0...1).contains(t), (-0.2...1.2).contains(u) else { continue }
            lanes.append((a + r * t, soffit - (stretch.a.y + (stretch.b.y - stretch.a.y) * t)))
        }
        let whole = place.stood(landmark.model(full: true)), cut = place.mesh(landmark.model(full: true))
        var lost: [UInt32: Float] = [:]
        for colour in Set(landmark.palette) { lost[colour] = Self.area(whole, colour) - Self.area(cut, colour) }
        let platforms = snapshot.platforms.filter { world.station(id: $0.platform.station)?.name == "宜蘭" }
        let middles = platforms.compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }.map { path -> SIMD2<Float> in
            let at = path.at(path.length / 2).point
            return SIMD2(at.x - place.centre.x, place.centre.z - at.z)
        }
        print("DECISION-2222 \(name): ground \(place.ground + Self.square) m, \(place.intrusion) m² (\(place.share * 100) %) cut \(lost.filter { $0.value > 0.01 }.map { (String($0.key, radix: 16), $0.value) }), lanes under the bridge \(lanes.sorted { $0.at.x < $1.at.x }), platforms' middles \(middles), houses \(builder.state.stations.houseFootprints.map { $0.map { SIMD2($0.x - place.centre.x, place.centre.z - $0.z) } })")
        XCTAssertLessThan(place.share, bought ? 0.0001 : 0.001, name)
        for full in [true, false] { XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0.01, "\(name) \(full)") }
        XCTAssertFalse(lanes.isEmpty, "\(name): the tracks under the bridge")
        // Every foot of it stays, or a pier or a wall would hang in the air.
        func feet(_ mesh: Map3DMesh) -> Set<SIMD2<Float>> { Set(mesh.vertices.filter { $0.y < place.ground + 0.01 }.map { SIMD2($0.x, $0.z) }) }
        XCTAssertGreaterThan(feet(whole).count, 20, name)
        XCTAssertEqual(feet(cut), feet(whole), "\(name): a foot of it cut away")
        guard bought else { return }
        // The people's room over the platforms as the game lays them.
        var people = Map3DTrainRoom()
        for platform in builder.state.platforms.laidPlatforms {
            let path = try XCTUnwrap(Map3DStreetLife.Path(platform.line)), steps = max(1, Int(path.length / 4))
            people.add(line: (0...steps).map { step in
                let at = path.at(path.length * Float(step) / Float(steps))
                return at.point + at.right * platform.offset
            }, half: platform.width / 2, above: Map3DScene.Builder.stationPlatformAbove, ground: 0, below: 0.3)
        }
        XCTAssertFalse(people.stretches.isEmpty, name)
        XCTAssertLessThan(people.intrusion(of: whole), 0.01, "\(name): in the platforms")
        let stop = try XCTUnwrap(world.stations.first { $0.name == "宜蘭" }?.id, name)
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), name)
        let reach = try XCTUnwrap(landmark.station?.platformReach)
        XCTAssertFalse(middles.isEmpty, name)
        XCTAssertTrue(middles.contains { place.standsFor(place.centre + Map3DPoint($0.x, 0, -$0.y), reach: reach - 3) }, "\(name): only just")
        XCTAssertEqual(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.count, platforms.count, "\(name)'s platforms stay")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "\(name): the game's station building in it")
        }
    }

    // MARK: -

    private static let waterGrid = Result {
        try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
    }

    /// The scene round it in a game begun `east` and `north` metres from
    /// it; its ground as the map draws it, levelled and let down to its
    /// water.
    private static func scene(east: Double, north: Double) throws -> (Map3DScene.Builder, RealWorldFrame) {
        let degree = 111_319.49
        let latitude = landmark.latitude + north / degree
        let longitude = landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))
        let grid = try waterGrid.get()
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        var world = GameWorld.newGame(anchor: anchor, land: [], water: grid.cells(frame: start, bounds: GameWorld.newGameBounds))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * metre
        let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world,
                                         heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        builder.state.water.grid = grid
        builder.levelGround(under: world.railwaySnapshot())
        return (builder, frame)
    }

    /// The paving of `model` (its level tops less than half a metre over the
    /// studio's 0), a point every metre or so of it.
    private static func paving(of model: LandmarkMesh) -> [SIMD3<Float>] {
        var spots: [SIMD3<Float>] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard corners.allSatisfy({ $0.nz > 0.9 && $0.z > square && $0.z < square + 0.5 }) else { continue }
            let (a, b, c) = (SIMD3(corners[0].x, corners[0].y, corners[0].z), SIMD3(corners[1].x, corners[1].y, corners[1].z),
                             SIMD3(corners[2].x, corners[2].y, corners[2].z))
            let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) {
                    spots.append(a + (b - a) * (Float(i) / Float(steps)) + (c - a) * (Float(j) / Float(steps)))
                }
            }
        }
        return spots
    }

    /// The area of the triangles of `mesh` in `colour`.
    private static func area(_ mesh: Map3DMesh, _ colour: UInt32) -> Float {
        var area: Float = 0
        for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let (a, b, c) = (mesh.vertices[Int(mesh.indices[at])], mesh.vertices[Int(mesh.indices[at + 1])], mesh.vertices[Int(mesh.indices[at + 2])])
            guard a.color == colour else { continue }
            area += Map3DPoint(b.x - a.x, b.y - a.y, b.z - a.z).cross(Map3DPoint(c.x - a.x, c.y - a.y, c.z - a.z)).length / 2
        }
        return area
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    /// How far the stretch of road from `a` to `b` (metres east and north)
    /// is from the plan of `model`, nothing where it runs through it; one
    /// with nothing of the model within 20 m is infinitely far.
    private static func distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>, to model: LandmarkMesh) -> Float {
        func at(_ p: SIMD2<Float>) -> Map3DPoint { Map3DPoint(p.x, 0, -p.y) }
        func side(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ r: SIMD2<Float>) -> Bool { (q.x - p.x) * (r.y - p.y) > (q.y - p.y) * (r.x - p.x) }
        var least = Float.infinity
        for index in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[index + $0])] }.map { SIMD2($0.x, $0.y) }
            let low = pointwiseMin(pointwiseMin(corners[0], corners[1]), corners[2]) - 20
            let high = pointwiseMax(pointwiseMax(corners[0], corners[1]), corners[2]) + 20
            guard min(a.x, b.x) < high.x, max(a.x, b.x) > low.x, min(a.y, b.y) < high.y, max(a.y, b.y) > low.y else { continue }
            if inside(a, corners) { return 0 }
            for k in 0..<3 {
                let c = corners[k], d = corners[(k + 1) % 3]
                if side(a, b, c) != side(a, b, d), side(c, d, a) != side(c, d, b) { return 0 }
                least = min(least, Map3DScene.Builder.distance(at(c), at(a), at(b)), Map3DScene.Builder.distance(at(a), at(c), at(d)),
                            Map3DScene.Builder.distance(at(b), at(c), at(d)))
            }
        }
        return least
    }

    private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }
}
