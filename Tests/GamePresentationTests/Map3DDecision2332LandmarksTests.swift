import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2332: the Tokaido Shinkansen's Torikai depot in Settsu and Fung
/// Ying Seen Koon in Fanling, from the studio's models: where they were
/// surveyed, at one height over the sea from each of their maps' beginnings,
/// before the lines beside them are bought and after; no train through the
/// workshops' walls, though the bought line passes them more closely than the
/// real one; the temple's gate at the height of its road and the ground over
/// none of its courts; of the real buildings only their own not drawn again,
/// no street, tree or lamp of the map's in them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2332LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let depot = Checks.Site(landmark: Map3DTorikaiDepot.registration, origin: (34.7836788877, 135.5806199889), shift: (0, 0),
                                           faces: (8_380, 3_088), box: [-219.48, 219.48, -209.81, 209.80], foot: -1, covered: 0, bare: 0, own: 8, neighbours: 40)
    private static let temple = Checks.Site(landmark: Map3DFungYingSeenKoon.registration, origin: (22.4902855463, 114.1381144048), shift: (0.16, -9.01),
                                            faces: (5_592, 2_398), box: [-70.06, 70.06, -75.93, 75.94], foot: 20, covered: 0, bare: 0, own: 35, neighbours: 20)
    private static let sites = [depot, temple]

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it.
    func testTheyStandAsSurveyed() throws { try Checks.checkModels(Self.sites) }

    /// From each of their maps' beginnings the same ground, and their feet
    /// where they were surveyed.
    func testOneGroundWhereverTheGameBegan() throws {
        for site in Self.sites {
            let landmark = site.landmark, ground = try Self.ground(landmark)
            XCTAssertEqual(ground.layout.starts.count, landmark.map == "hongkong" ? 0 : 6)
            var seen = Set<[Float]>()
            for start in ground.layout.starts.isEmpty ? [0] : Array(ground.layout.starts.indices) {
                let (builder, _) = try Self.scene(landmark, start: start)
                XCTAssertEqual(max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink, site.foot, accuracy: 0.05, landmark.id)
                seen.insert(stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4).flatMap { x in
                    stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4).map { builder.steadyGround(x: x, z: -$0) }
                })
            }
            XCTAssertEqual(seen.count, 1, landmark.id)
            print("DECISION-2332 \(landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every beginning")
        }
    }

    /// The house between the temple's bank and its drive is drawn as before.
    func testTheDepotOnTheMap() throws { try Checks.checkMap(Self.depot) }
    func testTheTempleOnTheMap() throws { try Checks.checkMap(Self.temple) }

    /// The ground as the map lays it: none over a floor or a court, no hole
    /// beside them, nothing cut away with nothing over it.
    func testTheLaidGround() async throws {
        for site in Self.sites {
            for (name, world) in [("before", nil), ("bought", try await Self.bought(site.landmark))] {
                try checkLaid(site, name, world)
            }
        }
    }

    private func checkLaid(_ site: Checks.Site, _ name: String, _ world: GameWorld?) throws {
        let landmark = site.landmark
        var (builder, frame) = try Self.scene(landmark, world)
        XCTAssertEqual(builder.state.terraces.stands[landmark.id], landmark.terraces.isEmpty ? nil : true)
        let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
        XCTAssertEqual(foot, site.foot, accuracy: 0.01, "\(landmark.id) \(name)")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id) \(name)")
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            let panes = landmark.model(full: full).vertices.filter { $0.layer == LandmarkMesh.curtain }
                .map { $0.z + foot - builder.steadyGround(x: $0.x, z: -$0.y) }.min()
            if let panes {
                print("DECISION-2332 \(landmark.id) \(name): its lowest pane \(panes) m over the ground")
                XCTAssertGreaterThan(panes, 0, "\(landmark.id) \(name): a window in the ground")
            }
            // The highest of it over a point; and whether it is level there, no
            // batter or the toe of a bank, which go down into the ground.
            func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            var spots = 0, over = -Float.infinity, bare = 0, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0, buried = Float.zero
            for x in stride(from: site.box[0] - 1.77, to: site.box[1] + 2, by: 1.5) {
                for y in stride(from: site.box[2] - 1.77, to: site.box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }, terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                    if let highest = top(x, y) {
                        spots += 1
                        if let ground {
                            let rise = ground - highest
                            if rise > -0.02, !level(x, y, highest) { toes += 1; buried = max(buried, rise) } else if rise > over { (over, worst) = (rise, (x, y)) }
                        }
                        // A millimetre for rounding: a court and the model's paving are one plane.
                        if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) - 0.001 { bare += 1 }
                    } else if terrace?.surface != nil {
                        continue
                    } else if terrace != nil {
                        bare += 1
                    } else if ground == nil {
                        holes.append((x, y))
                    }
                }
            }
            print("DECISION-2332 \(landmark.id) \(name) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over their floors at \(worst), over \(toes) spots of their banks' toes, \(buried) m at most; \(bare) bare, \(holes.count) holes \(holes.prefix(6))")
            XCTAssertGreaterThan(spots, 3_000, name)
            XCTAssertLessThan(over, 0, "\(landmark.id) \(name): the laid ground at \(worst)")
            XCTAssertLessThan(buried, 2.2, "\(landmark.id) \(name): a bank's toe")
            XCTAssertLessThan(toes, spots * 7 / 100, "\(landmark.id) \(name): the banks' toes")
            XCTAssertEqual(bare, 0, "\(landmark.id) \(name): cut with nothing over it")
            XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
        }
    }

    /// Pak Wo Road's gate is on the road: the ground just outside the foot of
    /// its steps and of the wall either side within a metre of its paving,
    /// 24.23 m over the datum.
    func testTheGateIsOnTheRoad() async throws {
        for (name, world) in [("before", nil), ("bought", try await Self.bought(Self.temple.landmark))] {
            let (builder, _) = try Self.scene(Self.temple.landmark, world)
            let grounds = [(57.5, 73.5), (62.7, 66.5), (65, 60)].map { (at: (Float, Float)) in builder.steadyGround(x: at.0, z: -at.1) }
            print("DECISION-2332 the ground before the gate \(name): \(grounds)")
            for ground in grounds { XCTAssertEqual(ground, 24.23, accuracy: 1, name) }
        }
    }

    /// No train through the workshops: over every track beside them, to 1.7 m
    /// either side and from its rails to 4.5 m, there is nothing of them. The
    /// Tokaido Shinkansen as it is bought passes the north-eastern corner's
    /// eaves with 1.9 m from its track's middle, a car being 3.38 m wide.
    func testTheTrainsClearTheWorkshops() async throws {
        let landmark = Self.depot.landmark, world = try await Self.bought(landmark)
        let (builder, _) = try Self.scene(landmark, world)
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            var spots = 0, tracks = 0
            for entry in world.railwaySnapshot().edges {
                let line = entry.geometry.points(from: 0, to: entry.edge.length).map { builder.point($0) }
                var beside = false
                for (a, b) in zip(line, line.dropFirst()) {
                    let along = Map3DPoint(b.x - a.x, 0, b.z - a.z), length = along.length
                    guard length > 0.01, min(hypot(a.x, a.z), hypot(b.x, b.z)) < 330 else { continue }
                    beside = true
                    let side = Map3DPoint(-along.z, 0, along.x) * (1 / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = a + (b - a) * (Float(step) / Float(steps))
                        for across in stride(from: Float(-1.7), through: 1.7, by: 0.34) {
                            let q = p + side * across
                            spots += 1
                            let blocked = [0.3, 1.5, 3, 4.5].contains { body.holds(q.x, -q.z, p.y + $0 + 1) }
                            XCTAssertFalse(blocked, "\(full): a train in it at \(q)")
                        }
                    }
                }
                if beside { tracks += 1 }
            }
            print("DECISION-2332 trains past the workshops \(full ? "near" : "far"): \(tracks) tracks, \(spots) spots clear")
            XCTAssertGreaterThan(tracks, 1)
        }
    }

    /// With the lines beside them laid each still stands, on the same foot, no
    /// track through it: the workshops too, whose registered body is drawn in
    /// from the side of the line for it.
    func testBesideTheirLines() async throws {
        for site in Self.sites {
            let landmark = site.landmark, world = try await Self.bought(landmark)
            let (before, _) = try Self.scene(landmark)
            var (after, frame) = try Self.scene(landmark, world)
            var moved = Float.zero, at: (Float, Float) = (0, 0)
            for x in stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4) {
                for y in stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4) {
                    let by = abs(after.steadyGround(x: x, z: -y) - before.steadyGround(x: x, z: -y))
                    if by > moved { (moved, at) = (by, (x, y)) }
                }
            }
            let snapshot = world.railwaySnapshot(), body = Solid(landmark.model(full: true))
            let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) })
            let lines = snapshot.edges.map { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }
            let near = lines.flatMap { line in zip(line, line.dropFirst()).filter { min(hypot($0.x, $0.z), hypot($1.x, $1.z)) < 500 } }
            let nearest = near.flatMap { a, b in
                points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }
            }.min() ?? .infinity
            print("DECISION-2332 \(landmark.id) bought: the ground moved \(moved) m at \(at), the nearest track \(nearest) m")
            XCTAssertEqual(max(after.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink, site.foot, accuracy: 0.05, landmark.id)
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id): gone with the line bought")
            XCTAssertFalse(near.contains { a, _ in !body.crossings(a.x, -a.z).isEmpty }, "\(landmark.id): a track in it")
            if landmark.id == Self.depot.landmark.id {
                // The low wall at its south-western end, under the rails; what
                // a train passes, testTheTrainsClearTheWorkshops has.
                XCTAssertGreaterThan(nearest, 1.6)
                XCTAssertLessThan(nearest, 5, "the line beside the workshops")
            } else {
                XCTAssertLessThan(moved, 0.05, "the temple's corners are fixed")
                XCTAssertGreaterThan(nearest, 90, landmark.id)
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

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses either is free from half a metre over the ground to
    /// five metres.
    func testTheStreets() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, frame) = try Self.scene(landmark)
            let foot = site.foot, body = Solid(landmark.model(full: true))
            let map = Map3DBaseMap(tiles: try Sites.baseMap(checks), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
                .cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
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
            print("DECISION-2332 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in either; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, _) = try Self.scene(landmark)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(checks), cityTiles: [], heights: try Self.ground(landmark).heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2332 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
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
                XCTAssertEqual(colours(Map3DVertex.glowing), Set(landmark.glowing.map { landmark.palette[$0] }), name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), Set(landmark.glass.map { landmark.palette[$0] }), name)
                XCTAssertTrue(colours(LandmarkMesh.plain).contains(Map3DPalette.slateRoofTile), "\(name): its roofs")
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit) + Map3DLandmarkNightLightingTests.share(model, Map3DVertex.glowing)
                print("DECISION-2332 \(name): lit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.2, name)
            }
        }
    }

    // MARK: -

    /// The map with the line beside a landmark bought.
    private static func bought(_ landmark: Map3DLandmarkRegistration) async throws -> GameWorld {
        try await (landmark.map == "hongkong" ? hongKong : kansai).value
    }

    /// A game on Kansai's map with the Tokaido Shinkansen past its depot.
    private static let kansai = Task { @MainActor () throws -> GameWorld in
        let session = try KansaiRailwaysTests.kansai(balance: Money(10_000_000_000_000), rules: .realistic)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "tokaidoshinkansen:TK" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        return session.world
    }

    /// One on Hong Kong's with the East Rail Line past Fanling.
    private static let hongKong = Task { @MainActor () throws -> GameWorld in
        let session = try HongKongMapTests.hongKong(demo: true)
        let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) { $0.lineKey == "hkmtr|EAL" }
        XCTAssertGreaterThanOrEqual(outcome?.lines ?? 0, 1, session.message?.text ?? "")
        return session.world
    }

    private static func ground(_ landmark: Map3DLandmarkRegistration) throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
    }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it and its cuts planned.
    private static func scene(_ landmark: Map3DLandmarkRegistration, _ played: GameWorld? = nil,
                              start: Int = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try ground(landmark)
        var world = played ?? GameWorld.newOverseasGame(ground, start: start)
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
