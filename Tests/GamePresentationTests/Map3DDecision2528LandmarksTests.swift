import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2528: the Lo Pan Temple in Kennedy Town, from the studio's
/// model: where it was surveyed, the ground over none of its floors and no
/// footing in the air, the real lines round it laid too; clear of the
/// streets and of Hong Kong's footbridges; of the real buildings only its own
/// not drawn again, no tree or lamp of the map's in it; its light after dark.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
///
/// The worlds and scenes are made once, read by every test and let go when
/// the class is done; a test that changes one changes its own copy.
@MainActor
final class Map3DDecision2528LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops
    private typealias Scene = (builder: Map3DScene.Builder, frame: RealWorldFrame)

    private static let landmark = Map3DHKLoPanTemple.registration
    private static let triangles = (near: 4_144, far: 1_336)
    private static let site = Sites.Site(landmark: landmark, origin: (22.282991484524665, 114.13193950104882), middle: .zero, triangles: triangles, floor: 0)
    /// Its foot over the datum, and how deep its shallowest footing is in the
    /// drawn ground at least.
    private static let foot: ClosedRange<Float> = 56.64...56.66, buried: Float = 0.2
    /// How far over a street what stands over it is at least.
    private static let clearance: Float = 4.5

    /// Every triangle kept, near and far in one box, registered at the
    /// studio's origin.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
        XCTAssertEqual(landmark.latitude, Self.site.origin.latitude, accuracy: 1e-9)
        XCTAssertEqual(landmark.longitude, Self.site.origin.longitude, accuracy: 1e-9)
        for (full, faces) in [(true, Self.triangles.near), (false, Self.triangles.far)] {
            let model = landmark.model(full: full), vertices = model.vertices
            XCTAssertEqual(model.indices.count / 3, faces)
            XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)))
            for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                XCTAssertEqual(high - low, size, accuracy: 0.02, "\(full)")
                XCTAssertEqual((high + low) / 2, 0, accuracy: 0.1, "\(full)")
            }
            XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(full)")
            XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(full)")
        }
    }

    /// Every footing goes down into the drawn ground, whichever of 64 places
    /// in a 64 m square the scene is laid from, and with the real lines laid.
    func testNoFootingShows() async throws {
        let half = Self.landmark.size
        var feet: [(x: Float, y: Float, bottom: Float)] = []
        for body in Self.bodies {
            for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 0.5) {
                for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 0.5) {
                    if let bottom = body.crossings(x, y).map(\.height).min(), bottom < Self.landmark.sink - 0.1 { feet.append((x, y, bottom)) }
                }
            }
        }
        var low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
        func look(_ scene: Scene, east: Float, north: Float) {
            let foot = scene.builder.steadyGround(x: -east, z: north) - Self.landmark.sink
            foots.insert(foot)
            for spot in feet {
                let under = scene.builder.steadyGround(x: spot.x - east, z: north - spot.y) - foot - spot.bottom
                if under < low { (low, bare) = (under, (spot.x, spot.y)) }
            }
        }
        for step in 0..<64 {
            let east = Double(step % 8) * 8, north = Double(step / 8) * 8
            look(try Self.lay(try Self.begun(), east: east, north: north), east: Float(east), north: Float(north))
        }
        look(try await Self.bought(), east: 0, north: 0)
        print("DECISION-2528 \(feet.count) footings in 65 scenes, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
        XCTAssertGreaterThan(feet.count, 200)
        XCTAssertGreaterThan(low, Self.buried, "a footing in the air at \(bare)")
        for foot in foots { XCTAssertTrue(Self.foot.contains(foot), "its foot at \(foot)") }
    }

    /// The ground as the map lays it, its lawns and parks too, the lines round
    /// it laid or not: under every floor, and no hole beside it.
    func testTheLaidGround() async throws {
        let half = Self.landmark.size
        for (name, scene) in [("as begun", try Self.scene()), ("bought", try await Self.bought())] {
            var (builder, frame) = scene
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id), name)
            let foot = Self.foot(builder)
            builder.nearMeshes = [:]
            builder.target = .near
            builder.addGround(water: false)
            builder.addTerraceBeds()
            let cover = Map3DBaseMap(tiles: try Sites.baseMap(Self.site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            _ = builder.addBaseMap(Map3DBaseMap(areas: cover.areas))
            let laid = Tops(Array(builder.nearMeshes.values).flatMap(Self.corners)
                .filter { $0.contains { abs($0.x) < half.x / 2 + 80 && abs($0.z) < half.y / 2 + 80 } })
            for (body, level) in zip(Self.bodies, ["near", "far"]) {
                var spots = 0, over = -Float.infinity, worst: (Float, Float) = (0, 0), holes: [(Float, Float)] = []
                for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: 0.45) {
                    for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: 0.45) {
                        let ground = laid.heights(x, -y).max().map { $0 - foot }
                        if let highest = body.crossings(x, y).map(\.height).max() {
                            spots += 1
                            if let ground, ground - highest > over { (over, worst) = (ground - highest, (x, y)) }
                        } else if ground == nil {
                            holes.append((x, y))
                        }
                    }
                }
                print("DECISION-2528 \(name) \(level): \(spots) spots, the laid ground \(over) m over its floors at \(worst); \(holes.count) holes \(holes.prefix(4))")
                XCTAssertGreaterThan(spots, 250)
                XCTAssertLessThan(over, -0.05, "\(name) \(level): the laid ground over its floor at \(worst)")
                XCTAssertEqual(holes.count, 0, "\(name) \(level): no ground")
            }
        }
    }

    /// Of the real buildings only its own is not drawn again; No. 16 next
    /// door, which it was told to leave, stands; and none of those drawn has
    /// a corner in it.
    func testItsNeighboursAreDrawn() throws {
        let landmark = Self.landmark, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
        var (builder, frame) = try Self.scene()
        var bare = builder
        bare.target = .near
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        builder.target = .near
        let placed = Sites.triangles(builder), empty = Sites.triangles(bare), body = Self.bodies[0]
        var gone: [[Map3DPoint]] = [], stays: [[Map3DPoint]] = []
        for building in Map3DFootprints(tiles: try Self.tiles(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }, middle = Self.middle(ring)
            guard hypot(middle.x, middle.z) < reach else { continue }
            var alone = builder, before = bare
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            // One the map leaves out of itself is none of its doing.
            guard Sites.triangles(before) > empty else { continue }
            if Sites.triangles(alone) > placed { stays.append(ring) } else { gone.append(ring) }
        }
        // A neighbour's corner may be a hand's breadth in it, no more.
        let within = stays.filter { ring in
            ring.contains { corner in
                [(0.3, 0), (-0.3, 0), (0, 0.3), (0, -0.3)].allSatisfy { (east: Float, south: Float) in
                    !body.crossings(corner.x + east, -(corner.z + south)).isEmpty
                }
            }
        }
        func holds(_ rings: [[Map3DPoint]], _ spot: (east: Float, north: Float)) -> Bool {
            rings.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) }
        }
        print("DECISION-2528 not drawn \(gone.map { Self.middle($0) }.map { "(\($0.x), \(-$0.z))" }); \(stays.count) drawn within \(reach) m, \(within.count) with a corner over 0.3 m in it")
        XCTAssertEqual(gone.count, 1, "only its own is not drawn")
        for ring in gone { XCTAssertLessThan(Self.middle(ring).length, 6, "its own") }
        XCTAssertGreaterThan(stays.count, landmark.keeps.count)
        XCTAssertEqual(within.count, 0, "a neighbour in it")
        for spot in landmark.keeps { XCTAssertTrue(holds(stays, spot), "No. 16 next door at \(spot)") }
    }

    /// No street for cars, as wide as the map draws it, comes through it, and
    /// none of Hong Kong's footbridges, their stairs or the slopes' walls.
    func testTheStreetsAndFootbridgesAreClear() throws {
        let (builder, frame) = try Self.scene(), foot = Self.foot(builder)
        let map = Map3DBaseMap(tiles: try Sites.baseMap(Self.site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var near = 0, touching = Set<String>(), clear = Float.infinity
        for road in map.groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < 150 else { continue }
                near += 1
                let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                for step in 0...steps {
                    for across in -15...15 {
                        let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 15)
                        let over = (Self.bodies.compactMap { $0.crossings(p.x, -p.z).map(\.height).min() }.min() ?? .infinity) - (builder.steadyGround(x: p.x, z: p.z) - foot)
                        clear = min(clear, over)
                        if over < Self.clearance { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                    }
                }
            }
        }
        XCTAssertGreaterThan(near, 3)
        XCTAssertEqual(touching, [])

        let heights = try XCTUnwrap(try Self.ground().heights), bridges = try XCTUnwrap(heights.footbridges)
        var walks = builder
        walks.nearMeshes = [:]
        walks.closeMeshes = [:]
        walks.addHongKongWalkways(footbridges: bridges, slopes: heights.slopes, frame: frame)
        // A slope's face lies on the ground, under its floors
        // (``testTheLaidGround``); what rises over that is a bridge or a wall.
        let drawn = (Array(walks.nearMeshes.values) + Array(walks.closeMeshes.values)).flatMap(Self.corners), plan = Map3DPoint(1, 0, 1)
        let standing = drawn.filter { triangle in
            triangle.contains { $0.y > walks.steadyGround(x: $0.x, z: $0.z) + 0.5 }
        }
        let closest = standing.flatMap { $0 }.map { Map3DPoint($0.x * plan.x, 0, $0.z * plan.z).length }.min() ?? .infinity
        let inside = standing.filter { triangle in
            let middle = (triangle[0] + triangle[1] + triangle[2]) * (1 / 3)
            return (triangle + [middle]).contains { !Self.bodies[0].crossings($0.x, -$0.z).isEmpty }
        }
        print("DECISION-2528 \(near) stretches of street round it, \(clear) m clear over them; \(drawn.count) triangles of footbridges and slopes, \(standing.count) over the ground, the nearest corner \(closest) m from its middle, \(inside.count) in it")
        XCTAssertFalse(drawn.isEmpty, "Kennedy Town's footbridges and slopes")
        XCTAssertEqual(inside.count, 0, "a footbridge or a wall in it")
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in it; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInIt() throws {
        let (builder, _) = try Self.scene()
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                               baseMap: try Sites.baseMap(Self.site), cityTiles: [], heights: try Self.ground().heights,
                               landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
        let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
        let standing = props.filter { !Self.bodies[0].crossings($0.x, -$0.z).isEmpty }
        print("DECISION-2528 \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
        XCTAssertTrue(standing.isEmpty, "\(standing)")
        XCTAssertFalse(props.isEmpty, "nothing round it")
    }

    /// With the real lines round it laid it still stands, on the same foot,
    /// over the Island line's tunnel and no track in it.
    func testBesideTheLinesLaid() async throws {
        var (after, frame) = try await Self.bought()
        let foot = Self.foot(after), lines = after.state.track.trackLines
        let nearest = lines.flatMap { line in zip(line.points, line.points.dropFirst()).map { ($0, $1, line.kind) } }
            .map { (away: Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)), kind: $2) }.min { $0.away < $1.away }
        print("DECISION-2528 bought: its foot \(foot), the nearest track \(nearest.map { "\($0)" } ?? "none")")
        XCTAssertTrue(Self.foot.contains(foot), "its foot at \(foot)")
        XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(Self.landmark.id), "gone with the lines laid")
        XCTAssertLessThan(try XCTUnwrap(nearest).away, 15, "the Island line under it")
        XCTAssertEqual(nearest?.kind, .tunnel)
        for line in lines where line.kind != .tunnel {
            XCTAssertTrue(line.points.allSatisfy { Self.bodies[0].crossings($0.x, -$0.z).isEmpty }, "a track in it")
        }
    }

    /// A line through it leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
            var (crossed, frame) = try Self.scene()
            crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
            XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(Self.landmark.id), stands, "\(kind)")
        }
    }

    /// After dark: the stone of its porch and the bands along its ridges are
    /// lit, the rest stays dark, near and far.
    func testItsLights() {
        let landmark = Self.landmark
        for full in [true, false] {
            let model = landmark.model(full: full), name = full ? "near" : "far"
            func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
            XCTAssertEqual(colours(Map3DVertex.floodlit), [landmark.palette[3]], name)
            XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
            XCTAssertEqual(colours(LandmarkMesh.curtain), [], name)
            let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
            print("DECISION-2528 \(name): floodlit \(lit) of it")
            XCTAssertGreaterThan(lit, 0, name)
            XCTAssertLessThan(lit, 0.2, name)
        }
    }

    // MARK: - Made once, let go at the end

    private static var solids: [Solid]?
    private static var world: GameWorld?
    private static var laid: Task<GameWorld, Error>?
    private static var scenes: [String: Scene] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            (solids, world, laid) = (nil, nil, nil)
            scenes = [:]
        }
        super.tearDown()
    }

    private static var bodies: [Solid] {
        if let solids { return solids }
        let made = [true, false].map { Solid(landmark.model(full: $0)) }
        solids = made
        return made
    }

    private static func ground() throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["hongkong"]).get()
    }

    private static func tiles() throws -> FootprintTiles {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let files = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    /// Hong Kong as the game begins.
    private static func begun() throws -> GameWorld {
        if let world { return world }
        var made = GameWorld.newOverseasGame(try ground())
        try made.mapGround()
        world = made
        return made
    }

    /// Hong Kong with the real lines laid within 1.5 km of the temple.
    private static func bought() async throws -> Scene {
        if let scene = scenes["bought"] { return scene }
        let task = laid ?? Task { @MainActor () throws -> GameWorld in
            let ground = try ground()
            var world = try begun()
            world.setUnlimitedFunds(true)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try HongKongRailwaysTests.railways()
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = 1_500 * Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let view = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
            XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            return session.world
        }
        laid = task
        let scene = try lay(try await task.value)
        scenes["bought"] = scene
        return scene
    }

    private static func scene() throws -> Scene {
        if let scene = scenes["begun"] { return scene }
        let scene = try lay(try begun())
        scenes["begun"] = scene
        return scene
    }

    /// The scene round it, the ground as the map draws it, its middle so far
    /// east and north of the temple.
    private static func lay(_ world: GameWorld, east: Double = 0, north: Double = 0) throws -> Scene {
        let ground = try ground(), frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let metre = Double(WorldCoordinate.unitsPerMetre), half = 400 * metre
        var at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        // The world's y runs south.
        (at.x, at.y) = (at.x + east * metre, at.y - north * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        builder.populateTrackLinesForClearance(snapshot)
        return (builder, frame)
    }

    private static func foot(_ builder: Map3DScene.Builder) -> Float {
        max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
    }

    private static func middle(_ ring: [Map3DPoint]) -> Map3DPoint {
        ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
