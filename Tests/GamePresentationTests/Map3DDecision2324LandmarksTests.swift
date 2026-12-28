import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2324: Nijo Castle in Kyoto and Otori Taisha in Sakai, each the
/// whole of its precinct, from the studio's models: where they were surveyed,
/// on ground fitted to a survey, at one height over the sea from each of
/// Kansai's beginnings, before the JR Hanwa Line beside Otori Taisha is
/// bought and after; the ground over none of their courts and no hole beside
/// them; the castle's own waters over the model's; its gates open; of the
/// real buildings only their own not drawn again, no tree or lamp of the
/// map's in them; their light after dark; Kansai's landmarks within 60 MB.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2324LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let nijo = Checks.Site(landmark: Map3DNijoCastle.registration, origin: (35.01396608, 135.74843542), shift: (2.28, -3.23),
                                          faces: (10_000, 4_198), box: [-256.23, 256.23, -193.47, 193.47], foot: 32, covered: 0, bare: 0, own: 50, neighbours: 100)
    private static let otori = Checks.Site(landmark: Map3DOtoriTaisha.registration, origin: (34.536397369744876, 135.46047737186476), shift: (0, 0),
                                           faces: (5_992, 2_600), box: [-123, 123, -92.5, 92.5], foot: 6, covered: 0, bare: 0, own: 20, neighbours: 240)
    private static let sites = [nijo, otori]

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it.
    func testTheyStandAsSurveyed() throws { try Checks.checkModels(Self.sites) }

    /// Every corner listed is one of the ground's, at its height, and the
    /// ground is the same from each of the map's six beginnings.
    func testOneGroundWhereverTheGameBegan() throws {
        let ground = try Self.kansai()
        XCTAssertEqual(ground.layout.starts.count, 6)
        for (site, surveyed) in zip(Self.sites, [Map3DNijoCastle.ground, Map3DOtoriTaisha.ground]) {
            var seen = Set<[Float]>()
            for start in ground.layout.starts.indices {
                var world = GameWorld.newOverseasGame(ground, start: start)
                try world.mapGround()
                var (builder, frame) = try Self.scene(site.landmark, world)
                let corners = builder.surveyedCorners(of: surveyed, frame: frame)
                XCTAssertEqual(corners.count, surveyed.corners.count, site.landmark.id)
                for corner in corners {
                    XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001, "\(site.landmark.id) from \(start)")
                }
                seen.insert(stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4).flatMap { x in
                    stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4).map { builder.steadyGround(x: x, z: -$0) }
                })
            }
            XCTAssertEqual(seen.count, 1, site.landmark.id)
            print("DECISION-2324 \(site.landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every beginning")
        }
    }

    func testNijoCastleOnTheMap() throws { try Checks.checkMap(Self.nijo) }
    func testOtoriTaishaOnTheMap() throws { try Checks.checkMap(Self.otori) }

    /// The ground as the map lays it: none over a floor or a court, no hole
    /// beside them, nothing cut away with nothing over it.
    func testTheLaidGround() async throws {
        let bought = try await Self.bought.value.world
        for site in Self.sites {
            for (name, world) in [("before", nil), ("bought", bought)] {
                try checkLaid(site, name, world)
            }
        }
    }

    private func checkLaid(_ site: Checks.Site, _ name: String, _ world: GameWorld?) throws {
        let landmark = site.landmark
        var (builder, frame) = try Self.scene(landmark, world)
        XCTAssertEqual(builder.state.terraces.stands[landmark.id], true)
        let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
        XCTAssertEqual(foot, site.foot, accuracy: 0.01, "\(landmark.id) \(name)")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id) \(name)")
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            // The highest of it over a point; and whether it is level there, no
            // batter or the toe of a bank, which go down into the ground.
            func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            var spots = 0, over = -Float.infinity, bare = 0, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0
            for x in stride(from: site.box[0] - 1.77, to: site.box[1] + 2, by: 1.5) {
                for y in stride(from: site.box[2] - 1.77, to: site.box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }, terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                    if let highest = top(x, y) {
                        spots += 1
                        if let ground {
                            let rise = ground - highest
                            if rise > -0.02, !level(x, y, highest) { toes += 1 } else if rise > over { (over, worst) = (rise, (x, y)) }
                        }
                        if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) { bare += 1 }
                    } else if terrace?.surface != nil {
                        continue
                    } else if terrace != nil {
                        bare += 1
                    } else if ground == nil {
                        holes.append((x, y))
                    }
                }
            }
            print("DECISION-2324 \(landmark.id) \(name) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over their floors at \(worst), over \(toes) spots of their banks' toes; \(bare) bare, \(holes.count) holes \(holes.prefix(6))")
            XCTAssertGreaterThan(spots, 12_000, name)
            XCTAssertLessThan(over, 0, "\(landmark.id) \(name): the laid ground at \(worst)")
            // Three on the line between two of the wood's triangles.
            XCTAssertLessThanOrEqual(bare, landmark.id == Self.otori.landmark.id ? 3 : 0, "\(landmark.id) \(name): cut with nothing over it")
            XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
        }
    }

    /// The castle's waters: over the model's, under the ground of their
    /// banks and its bridges.
    func testTheCastlesWaters() throws {
        let landmark = Self.nijo.landmark
        let (builder, _) = try Self.scene(landmark)
        let foot = landmark.baseHeight - landmark.sink
        for full in [true, false] {
            let model = landmark.model(full: full), body = Solid(model)
            var spots = 0, under = Float.infinity, drowned = 0, shore = Float.infinity
            for x in stride(from: Self.nijo.box[0] + 0.3, to: Self.nijo.box[1], by: 1) {
                for y in stride(from: Self.nijo.box[2] + 0.3, to: Self.nijo.box[3], by: 1) {
                    guard let water = landmark.terraces.first(where: { $0.surface == .water && $0.holds(x: x, y: y) }) else { continue }
                    spots += 1
                    let level = water.floor(x: x, y: y), found = body.crossings(x, y).map(\.height).max()
                    shore = min(shore, builder.steadyGround(x: x, z: -y) - foot - level)
                    if let found, found < level { under = min(under, level - found) }
                    if let found, found < level, found > level - 0.08 { drowned += 1 }
                }
            }
            print("DECISION-2324 water \(full): \(spots) m² of water, the model \(under) m or more under it, \(drowned) of floors awash; the ground there \(shore) m over it")
            XCTAssertGreaterThan(spots, 5_000)
            XCTAssertGreaterThan(shore, 0, "water over the ground")
        }
        // The way over the map's own moat to the gate, a little over its water.
        let causeway = try XCTUnwrap(landmark.terraces.first { $0.surface == .gravel })
        XCTAssertEqual(landmark.terraces.filter { $0.surface != .water }.count, 1)
        for corner in causeway.ring {
            XCTAssertEqual(foot + corner.z - builder.steadyGround(x: corner.x, z: -corner.y), 0.1, accuracy: 0.01)
        }
    }

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses either is free from half a metre over the ground to
    /// five metres, so the castle's north gate keeps its five metres.
    func testTheStreets() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, frame) = try Self.scene(landmark)
            let foot = landmark.baseHeight - landmark.sink, body = Solid(landmark.model(full: true))
            let map = Map3DBaseMap(tiles: try Sites.baseMap(checks), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var through: [String: (steps: Int, blocked: Int)] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01 else { continue }
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps))
                        let across = stride(from: Float(-1), through: 1, by: 0.25).map { p + side * $0 }
                        guard across.contains(where: { !body.crossings($0.x, -$0.z).isEmpty }) else { continue }
                        let blocked = across.contains { q in
                            let ground = max(builder.steadyGround(x: q.x, z: q.z) - foot, 0)
                            return [0.5, 1.5, 2.5, 3.5, 4.5, 5].contains { body.holds(q.x, -q.z, ground + $0) }
                        }
                        let key = "\(road.kind) \(Int(p.x / 20) * 20) \(Int(-p.z / 20) * 20)"
                        through[key, default: (0, 0)].steps += 1
                        if blocked { through[key, default: (0, 0)].blocked += 1 }
                    }
                }
            }
            print("DECISION-2324 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// With the JR Hanwa Line and the Kansai Airport express laid, both still
    /// stand, on the same ground; no train comes within ten metres of the
    /// shrine's wood.
    func testBesideTheHanwaLine() async throws {
        let session = try await Self.bought.value
        for site in Self.sites {
            let landmark = site.landmark
            let (before, _) = try Self.scene(landmark)
            var (after, frame) = try Self.scene(landmark, session.world)
            var moved = Float.zero, at: (Float, Float) = (0, 0), under = Float.zero
            for x in stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4) {
                for y in stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4) {
                    let by = abs(after.steadyGround(x: x, z: -y) - before.steadyGround(x: x, z: -y))
                    if by > moved { (moved, at) = (by, (x, y)) }
                    if abs(x) < site.box[1], abs(y) < site.box[3] { under = max(under, by) }
                }
            }
            let snapshot = session.world.railwaySnapshot(), points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x.rounded(), $0.y.rounded()) })
            let lines = snapshot.edges.map { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }
            let nearest = lines.flatMap { line in
                zip(line, line.dropFirst()).filter { min(hypot($0.x, $0.z), hypot($1.x, $1.z)) < 500 }.flatMap { a, b in
                    points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }
                }
            }.min() ?? .infinity
            print("DECISION-2324 \(landmark.id) bought: the ground moved \(moved) m at \(at), under it \(under) m, the nearest track \(nearest) m")
            // The ground beside a line stays the game's own: at the shrine's
            // eastern edge up to 0.8 m lower than surveyed, along its bank.
            let most: (moved: Float, under: Float) = landmark.id == Self.otori.landmark.id ? (1.1, 0.9) : (0.01, 0.01)
            XCTAssertLessThan(moved, most.moved, "\(landmark.id) at \(at)")
            XCTAssertLessThan(under, most.under, landmark.id)
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id): gone with the line bought")
            if site.landmark.id == Self.otori.landmark.id {
                XCTAssertLessThan(nearest, 60, "the Hanwa Line is beside it")
                XCTAssertGreaterThan(nearest, 10)
            }
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for site in Self.sites {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Self.scene(site.landmark)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id), stands, "\(site.landmark.id) \(kind)")
            }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in either; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, _) = try Self.scene(landmark)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(checks), cityTiles: [], heights: try Self.kansai().heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2324 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(landmark.id): nothing round it")
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for site in Self.sites {
            let landmark = site.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), [], name)
                XCTAssertTrue(colours(LandmarkMesh.plain).contains(Map3DPalette.slateRoofTile), "\(name): its roofs")
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2324 \(name): floodlit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.2, name)
            }
        }
    }

    // MARK: -

    /// A game on Kansai's map with the two lines past Otori Taisha laid whole.
    private static let bought = Task { @MainActor () throws -> GameSession in
        let session = try KansaiRailwaysTests.kansai(balance: Money(10_000_000_000_000), rules: .realistic)
        session.news.isDemo = true
        let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) {
            ["jrwest|R", "jrwest|HRK"].contains($0.lineKey)
        }
        XCTAssertEqual(outcome?.lines, 2, session.message?.text ?? "")
        return session
    }

    private static func kansai() throws -> OverseasGround { try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get() }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it and its cuts planned.
    private static func scene(_ landmark: Map3DLandmarkRegistration, _ played: GameWorld? = nil) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try kansai()
        var world = played ?? GameWorld.newOverseasGame(ground)
        if played == nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return (builder, frame)
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
