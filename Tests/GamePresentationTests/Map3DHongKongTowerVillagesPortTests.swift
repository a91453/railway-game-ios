import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2299: Nina Tower in Tsuen Wan, Tsang Tai Uk in Sha Tin, the
/// southern berth of the Kwai Tsing Container Terminals and Kat Hing Wai in
/// Kam Tin, from the studio's models: each where it was surveyed, on ground
/// that is the same before and after the lines beside it are bought, its
/// foundations in it and its paving clear of it; clear of the streets and
/// the houses beside it, of the real buildings only its own not drawn again,
/// no tree or lamp of the map's in it; its light after dark on its lines and
/// windows.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DHongKongTowerVillagesPortTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let tower = Sites.Site(landmark: Map3DHKNinaTower.registration, origin: (22.36839629, 114.11273386), middle: [2.105, 0.095],
                                          triangles: (5_574, 2_398), floor: 0)
    private static let hakka = Sites.Site(landmark: Map3DHKTsangTaiUk.registration, origin: (22.3738171, 114.1905784), middle: [1.16, -1.87],
                                          triangles: (5_574, 2_394), floor: 0.32)
    private static let port = Sites.Site(landmark: Map3DHKKwaiTsingTerminals.registration, origin: (22.33991248, 114.12547559), middle: [2.405, 10.595],
                                         triangles: (9_000, 3_900), floor: 0.32)
    private static let punti = Sites.Site(landmark: Map3DHKKatHingWai.registration, origin: (22.43963149, 114.06399901), middle: [-0.815, -0.115],
                                          triangles: (5_554, 2_352), floor: 0.63)
    private static let sites = [tower, hakka, port, punti]

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin, so each stands
    /// where it was surveyed.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, OverseasMap.hongKong.packFolder, id)
            let (builder, frame) = try Self.scene(site)
            let at = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.05, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.05, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    XCTAssertEqual(try XCTUnwrap(values.min()), -size / 2, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual(try XCTUnwrap(values.max()), size / 2, accuracy: 0.02, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
        // The port's outline, turned with its quay, holds all of it.
        let body = try XCTUnwrap(Self.port.landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        for full in [true, false] {
            XCTAssertTrue(Self.port.landmark.model(full: full).vertices.allSatisfy { Map3DScene.Builder.comes(Map3DPoint($0.x, 0, -$0.y), within: 0.02, of: body) })
        }
    }

    /// After dark: what is lit, what glows and what stays dark, near and far.
    func testTheirLights() {
        for site in Self.sites {
            let landmark = site.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), vertices = model.vertices, name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(vertices.filter { $0.layer == layer }.map(\.color)) }
                func painted(_ slots: Set<Int>) -> Set<UInt32> { Set(slots.map { landmark.palette[$0] }) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), painted(landmark.floodlit), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), painted(landmark.glowing), name)
                // Kat Hing Wai's far model leaves out its houses' windows.
                XCTAssertEqual(colours(LandmarkMesh.curtain), landmark.id == Self.punti.landmark.id && !full ? [] : painted(landmark.glass), name)
                XCTAssertTrue(colours(LandmarkMesh.plain).contains(Map3DPalette.slateRoofTile), "\(name): its roofs")
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2299 \(name): floodlit \(share), glowing \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.glowing)), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.2, name)
            }
        }
    }

    /// The ground round each is the same before and after the lines beside
    /// it are bought, and so is the height it stands at; its foundations are
    /// in it all round, and it lies under every floor, once Tsang Tai Uk's
    /// hill is cut away.
    func testTheyStandOnTheGroundBeforeAndAfterTheLines() async throws {
        let bought = try await Self.bought.value
        for site in Self.sites {
            let landmark = site.landmark, half = landmark.size
            let (before, frame) = try Self.scene(site), (after, _) = try Self.scene(site, world: bought)
            for ground in Map3DSurveyedGrounds.grounds where ground.id == landmark.id {
                XCTAssertEqual(before.surveyedCorners(of: ground, frame: frame).count, ground.corners.count, "\(ground.id): every corner listed is one of the grid's")
                for (name, builder) in [("before", before), ("after", after)] {
                    for corner in ground.corners {
                        XCTAssertEqual(builder.steadyGround(x: corner.east, z: -corner.north), corner.height, accuracy: 0.1, "\(ground.id) \(name) \(corner)")
                    }
                }
            }
            let bodies = [true, false].map { Self.tops(landmark.model(full: $0), at: .zero) }
            var most: Float = 0, feet: [Float] = []
            for builder in [before, after] {
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                feet.append(foot)
                var buried = Float.infinity, uncut = -Float.infinity, over = -Float.infinity, worst: (Float, Float) = (0, 0), lowest = Float.infinity
                for x in stride(from: -half.x / 2 + 0.3, to: half.x / 2, by: 2) {
                    for y in stride(from: -half.y / 2 + 0.3, to: half.y / 2, by: 2) {
                        let ground = builder.steadyGround(x: x, z: -y)
                        most = max(most, abs(ground - before.steadyGround(x: x, z: -y)))
                        for body in bodies {
                            // Over the water there are only the cranes' booms.
                            guard let top = body.heights(x, -y).max(), let base = body.heights(x, -y).min(), base < 1 else { continue }
                            buried = min(buried, ground - foot)
                            lowest = min(lowest, ground)
                            uncut = max(uncut, ground - foot - top)
                            let terrace = landmark.terraces.first { $0.holds(x: x, y: y) }?.floor(x: x, y: y)
                            let left = min(terrace ?? .infinity, ground - foot) - top
                            if left > over { (over, worst) = (left, (x, y)) }
                        }
                    }
                }
                print("DECISION-2299 \(landmark.id): the ground at its middle \(own) m, its foot \(foot) m; the lowest ground at it \(lowest) m, its foot \(buried) m or more in it; the ground \(uncut) m over its paving before the cut, \(over) m after at \(worst)")
                XCTAssertGreaterThan(buried, 0.3, "\(landmark.id): its footings show")
                // A terrace's own level is its paving's: the ground is laid under it.
                XCTAssertLessThan(over, 0.001, "\(landmark.id): the ground over its paving")
            }
            print("DECISION-2299 \(landmark.id): with the lines bought its ground moves \(most) m at most")
            XCTAssertLessThan(most, 0.3, landmark.id)
            XCTAssertEqual(feet[0], feet[1], accuracy: 0.15, landmark.id)
        }
    }

    /// Tsang Tai Uk's ground as the map lays it: the hill behind it cut away
    /// over every court, no hole beside it, its forecourt level with the
    /// street before it.
    func testTheHillIsCutAwayOverTsangTaiUk() async throws {
        let landmark = Self.hakka.landmark
        for (name, world) in [("before", nil), ("after", try await Self.bought.value)] as [(String, GameWorld?)] {
            var (builder, frame) = try Self.scene(Self.hakka, world: world)
            builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
            XCTAssertEqual(builder.state.terraces.stands[landmark.id], true, name)
            let walls = try XCTUnwrap(builder.state.terraces.walls[landmark.id]), foot = landmark.baseHeight - landmark.sink
            builder.target = .near
            builder.addGround(water: false)
            let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < 130 && abs($0.z) < 130 } })
            for full in [true, false] {
                let body = Self.tops(landmark.model(full: full), at: Map3DPoint(0, foot, 0))
                var spots = 0, over = -Float.infinity, bare = 0, holes = 0
                for x in stride(from: Float(-60.3), to: 60, by: 0.5) {
                    for y in stride(from: Float(-46.3), to: 46, by: 0.5) {
                        let top = laid.heights(x, -y).max(), terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                        if let highest = body.heights(x, -y).max() {
                            spots += 1
                            if let top { over = max(over, top - highest) }
                            if let terrace, highest < foot + terrace.floor(x: x, y: y) - 0.01 { bare += 1 }
                        } else if terrace != nil {
                            bare += 1
                        } else if top == nil {
                            holes += 1
                        }
                    }
                }
                print("DECISION-2299 Tsang Tai Uk \(name) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over them; \(bare) bare, \(holes) holes; \(walls.triangleCount) triangles of walls")
                XCTAssertGreaterThan(spots, 15_000)
                XCTAssertLessThan(over, 0, "the ground over its paving")
                XCTAssertEqual(bare, 0, "cut where the model has no paving")
                XCTAssertEqual(holes, 0, "a hole beside it")
            }
        }
    }

    /// No street for cars runs through any of them (the port's own runs under
    /// its cranes); of the real buildings only its own are not drawn again,
    /// and none of the others is in it.
    func testOnTheMap() throws {
        let footprints = try HongKongBuildingsTests.tiles()
        // Of those not drawn, the few it stands on less than 60% of: too
        // near for both (a shop at the tower's podium, two sheds at the
        // village's eastern wall, a hut among the port's containers).
        for (site, own, partly) in [(Self.tower, 9, 1), (Self.hakka, 96, 2), (Self.port, 3, 1), (Self.punti, 164, 0)] {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 60
            var (builder, frame) = try Self.scene(site)
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            let body = Self.tops(site.landmark.model(full: true), at: Map3DPoint(0, -site.landmark.sink, 0))
            func inside(_ p: Map3DPoint) -> Bool { body.heights(p.x, p.z).contains { $0 < 5.5 } }
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, touching: [String: Float] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < reach else { continue }
                    streets += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps))
                        for way in [side, side * -1] {
                            // How far in from the road's edge the model is over it.
                            guard let deep = (0...20).last(where: { inside(p + way * (1 - Float($0) / 20)) }) else { continue }
                            let key = "\(road.kind) near \(Int(p.x)) \(Int(-p.z))"
                            touching[key] = max(touching[key] ?? 0, Float(deep) / 20 * half)
                        }
                    }
                }
            }
            builder.target = .near
            let placed = Sites.triangles(builder)
            var gone: [String] = [], beside = 0, stays: [(middle: SIMD2<Float>, ring: [Map3DPoint], corners: Int)] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Sites.triangles(before) > Sites.triangles(bare) else { continue }
                guard Sites.triangles(alone) > placed else {
                    // How much of it the model stands on, by metres.
                    let xs = ring.map(\.x), zs = ring.map(\.z)
                    var spots = 0, on = 0
                    for x in stride(from: try XCTUnwrap(xs.min()) + 0.5, to: try XCTUnwrap(xs.max()), by: 1) {
                        for z in stride(from: try XCTUnwrap(zs.min()) + 0.5, to: try XCTUnwrap(zs.max()), by: 1)
                        where Map3DScene.Builder.comes(Map3DPoint(x, 0, z), within: 0, of: ring) {
                            spots += 1
                            if !body.heights(x, z).isEmpty { on += 1 }
                        }
                    }
                    let share = Float(on) / Float(max(spots, 1))
                    if spots > 0, share < 0.6 { beside += 1 }
                    if share < 0.6 || spots > 2_000 { gone.append("(\(middle.x), \(-middle.z)) \(on) of \(spots) m², \(building.storeys) storeys, \(ring.filter(inside).count) corners of \(ring.count) in it") } else { gone.append("") }
                    continue
                }
                stays.append((SIMD2(middle.x, -middle.z), ring, ring.filter(inside).count))
            }
            let within = stays.filter { $0.corners > 0 }.map { "\($0.middle) \($0.corners) of \($0.ring.count)" }
            print("DECISION-2299 \(id): of \(streets) stretches of street, under it \(touching); not drawn \(gone.count) \(gone.filter { !$0.isEmpty }); \(stays.count) drawn within \(reach) m, with a corner in it \(within)")
            XCTAssertGreaterThan(streets, 0, id)
            XCTAssertTrue(touching.isEmpty, "\(id): on a street")
            XCTAssertEqual(gone.count, own, "\(id): \(gone.filter { !$0.isEmpty })")
            XCTAssertEqual(beside, partly, "\(id): a neighbour taken with it: \(gone)")
            XCTAssertGreaterThan(stays.count, 5, id)
            XCTAssertTrue(within.isEmpty, "\(id): a building in it")
            for spot in site.landmark.keeps {
                XCTAssertTrue(stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.01, of: $0.ring) }, "\(id): the neighbour at \(spot)")
            }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let ground = try HongKongMapTests.ground()
        for site in Self.sites {
            let (builder, _) = try Self.scene(site)
            let half = Double(max(site.landmark.size.x, site.landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: ground.heights,
                                   landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil, water: ground.water)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Self.tops(site.landmark.model(full: true), at: .zero)
            let standing = props.filter { !body.heights($0.x, $0.z).isEmpty }
            print("DECISION-2299 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            // The map has none of its own in the port.
            XCTAssertEqual(props.isEmpty, site.landmark.id == Self.port.landmark.id, "\(site.landmark.id): what is round it")
        }
    }

    /// The Tuen Ma, Airport Express and Tung Chung lines pass clear of them,
    /// near enough to be seen from the train, and all four stand on; a line
    /// through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() async throws {
        let world = try await Self.bought.value, snapshot = world.railwaySnapshot()
        for (site, near) in [(Self.tower, Float(120)...260), (Self.hakka, 30...120), (Self.port, 200...560), (Self.punti, 200...400)] {
            var (builder, frame) = try Self.scene(site, world: world)
            _ = builder.addTrack(snapshot)
            let points = site.landmark.model(full: false).vertices.map { Map3DPoint($0.x, 0, -$0.y) }
            var nearest = Float.infinity
            for line in builder.state.track.trackLines where line.kind != .tunnel {
                for (a, b) in zip(line.points, line.points.dropFirst()) where min(hypot(a.x, a.z), hypot(b.x, b.z)) < 700 {
                    nearest = min(nearest, points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity)
                }
            }
            print("DECISION-2299 \(site.landmark.id): the nearest track in the open \(nearest) m away")
            XCTAssertTrue(near.contains(nearest), "\(site.landmark.id): \(nearest)")
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(site.landmark.id), site.landmark.id)
        }
        func stands(_ site: Sites.Site, _ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) throws -> Bool {
            var (crossed, frame) = try Self.scene(site)
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id)
        }
        for site in Self.sites {
            XCTAssertFalse(try stands(site, [-300, 0], [300, 0]), "\(site.landmark.id): through it")
            XCTAssertTrue(try stands(site, [-300, 0], [300, 0], .tunnel), "\(site.landmark.id): a tunnel under it")
        }
        XCTAssertTrue(try stands(Self.port, [150, -230], [252, -130]), "past the port's south-eastern side, inside its box")
    }

    // MARK: -

    /// A game with the Tuen Ma, Airport Express and Tung Chung lines laid,
    /// once for the tests that ask.
    private static let bought = Task { @MainActor () throws -> GameWorld in
        let session = try HongKongMapTests.hongKong(demo: true)
        let lines: Set<String> = ["hkmtr|TML", "hkmtr|AEL", "hkmtr|TCL"]
        let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) { lines.contains($0.lineKey) }
        XCTAssertGreaterThanOrEqual(outcome?.lines ?? 0, 3, session.message?.text ?? "")
        return session.world
    }

    /// The scene round a landmark's middle, its ground as the map draws it.
    private static func scene(_ site: Sites.Site, world played: GameWorld? = nil) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        guard let world = played else { return try Sites.scene(site) }
        let ground = try HongKongMapTests.ground(), landmark = site.landmark, frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 700 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return (builder, frame)
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }

    private static func tops(_ model: LandmarkMesh, at foot: Map3DPoint) -> Tops {
        Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint(foot.x + $0.x, foot.y + $0.z, foot.z - $0.y) }
        })
    }
}
