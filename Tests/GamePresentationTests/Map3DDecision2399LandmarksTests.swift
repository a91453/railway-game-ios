import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2399: Taiwan Railway's Tanzi Station on its viaduct and Taitung
/// Railway Art Village, the studio's two models: as they were passed; their
/// feet in the ground and their floors out of it wherever the game began;
/// Tanzi on its line's rails with nothing in the trains' room, none of the
/// game's own building and platforms in it and its platforms beside the
/// trains, the streets under it open; the village with the ground cut away
/// over its lawns and nowhere else; of the real buildings only their own
/// not drawn again; and their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2399LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let tanzi = Map3DTanziTRAStation.registration
    private static let village = Sites.Site(landmark: Map3DTaitungRailwayArtVillage.registration, origin: (22.7524, 121.1476), middle: [-62.54, -41.77],
                                            triangles: (5_472, 2_390), floor: 0)

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright
    /// panes are windows.
    func testTheModelsAreTheStudios() throws {
        for (landmark, counts, box) in [
            (Self.tanzi, (8_844, 3_516), [-30.80, 30.80, -144.01, 144.01, 0, 27.66]),
            (Self.village.landmark, (5_472, 2_390), [-220.39, 220.39, -188.11, 188.11, 0, 16.52]),
        ] as [(Map3DLandmarkRegistration, (Int, Int), [Float])] {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? counts.0 : counts.1, name)
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()], box) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
                }
                let windows = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
                XCTAssertFalse(windows.isEmpty, name)
                XCTAssertTrue(windows.allSatisfy { $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.5 }, name)
                let lit = Set(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
                XCTAssertEqual(lit, Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                print("DECISION-2399 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)), glowing \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.glowing)), glass \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.curtainGlass)) of it")
            }
        }
    }

    // MARK: - Tanzi

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every pier and stair goes on down into the ground, the
    /// hall's glass is out of it, and the station stands on its line's rails
    /// with no more than the edge of its deck under them cut away.
    func testTanziStandsOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let landmark = Self.tanzi, all = [true, false].map { landmark.model(full: $0).vertices }
        let feet = all.flatMap { $0.filter { $0.z < 0.01 } }, stairs = all.flatMap { $0.filter { abs($0.z - 1.8) < 0.01 } }
        let doors = all[0].filter { $0.layer == Map3DVertex.curtainGlass && $0.z < landmark.sink + 1 }
        XCTAssertFalse(stairs.isEmpty)
        XCTAssertFalse(doors.isEmpty)
        var least = Float.infinity, stair = Float.infinity, covered = -Float.infinity, cut: Float = 0, rails: [Float] = []
        for step in 0..<16 {
            let world = try Self.world(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
            XCTAssertTrue(built.contains(landmark.id), "beginning \(step)")
            let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
            rails.append(try XCTUnwrap(place.rails, "beginning \(step)").drawn)
            cut = max(cut, place.share)
            func over(_ vertex: Map3DVertex) -> Float {
                builder.drawnGround(x: place.centre.x + vertex.x, z: place.centre.z - vertex.y) - place.height(of: vertex.z)
            }
            least = min(least, feet.map(over).min()!)
            stair = min(stair, stairs.map(over).min()!)
            covered = max(covered, doors.map(over).max()!)
        }
        print("DECISION-2399 \(landmark.id): feet \(least) m in the ground, stairs \(stair) m, the ground \(covered) m over the foot of the hall's glass, \(cut) cut away, rails \(rails.min() ?? 0)–\(rails.max() ?? 0)")
        XCTAssertGreaterThan(least, 1, "a pier in the air")
        XCTAssertGreaterThan(stair, 0, "a stair in the air")
        XCTAssertLessThan(covered, 0.8, "the hall's glass under the ground")
        XCTAssertLessThan(cut, 0.035, "cut away for the trains")
    }

    func testTanziBeforeAnythingIsBought() throws {
        let session = GameSession(world: try Self.world(Self.tanzi, east: 0, north: 0), language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        try checkTanzi(session, "nothing", bought: false, cut: 0.035)
    }

    /// The station by itself, as its pin's card sells it.
    func testTanziBoughtByItself() throws {
        try checkTanzi(try Self.alone("潭子", in: "tra_sched"), "the station alone", bought: true, cut: 0.02)
    }

    func testTanziInTheDemo() async throws {
        try checkTanzi(try await Map3DStudioStationPlacementTests.demo(at: "潭子", in: "tra_sched", laid: true), "the demo", bought: true, cut: 0.02)
    }

    private func checkTanzi(_ session: GameSession, _ name: String, bought: Bool, cut: Float) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.tanzi
        var (builder, built) = try Self.built(landmark, world: world, heights: session.heights, railways: session.railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        let gaps = Self.edges.map { u in Self.gaps(from: u, to: place) }
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        let depth = feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        print("DECISION-2399 \(name): rails \(place.rails?.drawn ?? -1) m over its foot, \(place.share) cut away, feet \(depth) m in the ground, platform edges to tracks \(gaps)")
        XCTAssertLessThanOrEqual(place.share, cut, "\(name): cut away for the trains")
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): m² in the trains' room")
        }
        XCTAssertGreaterThan(depth, 1, "\(name): a pier in the air")

        // The game's station it stands for: its own, and none beside it.
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        XCTAssertEqual(games.map(\.name), bought ? ["潭子"] : [], name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")
        try Map3DDaqingStationsTests.checkStreets(landmark, &builder, place, frame, "DECISION-2399 \(name)", reach: (40, 150))
        try checkBuildings(landmark, place.centre, [true, false].map { place.stood(landmark.model(full: $0)) }, &builder, frame, name)
    }

    /// Of the map's buildings only its own are not drawn, and none of the
    /// others is in it.
    private func checkBuildings(_ landmark: Map3DLandmarkRegistration, _ centre: Map3DPoint, _ meshes: [Map3DMesh],
                                _ builder: inout Map3DScene.Builder, _ frame: RealWorldFrame, _ name: String) throws {
        builder.target = .near
        let placed = Sites.triangles(builder), points = Set(meshes.flatMap(\.vertices).map { SIMD2($0.x, $0.z) })
        var gone: [SIMD2<Float>] = [], drawn = 0, kept = Set<Int>()
        for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, $0.z) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            guard hypot(middle.x - centre.x, middle.y - centre.z) < hypot(landmark.size.x, landmark.size.y) / 2 + 40 else { continue }
            var one = builder
            one.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            let local = SIMD2(middle.x - centre.x, centre.z - middle.y)
            if Sites.triangles(one) > placed {
                drawn += 1
                for (at, spot) in landmark.keeps.enumerated() where Map3DWuriStationsTests.inside(SIMD2(centre.x + spot.east, centre.z - spot.north), ring) {
                    kept.insert(at)
                }
                XCTAssertFalse(points.contains { Map3DWuriStationsTests.inside($0, ring) }, "\(name): the building round \(local) stands in \(landmark.id)")
            } else {
                gone.append(local)
            }
        }
        print("DECISION-2399 \(name): \(landmark.id): buildings gone \(gone), drawn \(drawn)")
        XCTAssertGreaterThan(drawn, 20, "\(name): \(landmark.id)")
        XCTAssertEqual(kept.count, landmark.keeps.count, "\(name): a neighbour not drawn, of \(landmark.keeps) only \(kept)")
        XCTAssertEqual(gone.count, 2, "\(name): \(gone)")
    }

    // MARK: - The village

    /// Whichever of the ground's 64 m squares the game began on: no footing
    /// in the air.
    func testTheyStandOnTheGround() throws {
        for site in [Self.village] {
            let landmark = site.landmark, half = landmark.size, step: Float = half.x < 20 ? 0.25 : 2
            var feet: [(x: Float, y: Float, bottom: Float)] = []
            for body in [true, false].map({ Solid(landmark.model(full: $0)) }) {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: step) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: step) {
                        if let bottom = body.crossings(x, y).map(\.height).min(), bottom < 0.1 { feet.append((x, y, bottom)) }
                    }
                }
            }
            var middle: (Float, Float) = (.infinity, -.infinity), low = Float.infinity, bare: (Float, Float) = (0, 0), foots = Set<Float>()
            for step in 0..<16 {
                let (builder, _) = try Sites.scene(site, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                middle = (min(middle.0, own), max(middle.1, own))
                foots.insert(foot)
                for spot in feet {
                    let buried = builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.bottom
                    if buried < low { (low, bare) = (buried, (spot.x, spot.y)) }
                }
            }
            print("DECISION-2399 \(landmark.id): \(feet.count) footings; the ground at its middle \(middle.0) to \(middle.1) m, its foot at \(foots.min()!) to \(foots.max()!) m, \(low) m or more in the ground (at \(bare))")
            XCTAssertGreaterThan(feet.count, 1_000, landmark.id)
            XCTAssertGreaterThan(low, 1, "\(landmark.id): a footing in the air at \(bare)")
        }
    }

    /// The ground as the map lays it, from several beginnings: none over a
    /// floor, a court or a step, no hole beside them, nothing cut away with
    /// nothing over it.
    func testTheLaidGround() throws {
        for site in [Self.village] {
            let landmark = site.landmark, half = landmark.size, pitch: Float = half.x < 20 ? 0.37 : 1.7
            let bodies = [true, false].map { Solid(landmark.model(full: $0)) }
            for (east, north) in [(0.0, 0.0), (24, 40), (48, 16)] {
                var (builder, frame) = try Sites.scene(site, east: east, north: north)
                builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
                XCTAssertEqual(builder.state.terraces.stands[landmark.id], true, landmark.id)
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
                let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
                builder.nearMeshes = [:]
                builder.target = .near
                builder.addGround(water: false)
                let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < half.x / 2 + 40 && abs($0.z) < half.y / 2 + 40 } })
                for (body, name) in zip(bodies, ["near", "far"]) {
                    var spots = 0, over = -Float.infinity, worst: (Float, Float) = (0, 0), holes: [(Float, Float)] = [], bare: [(Float, Float)] = []
                    for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: pitch) {
                        for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: pitch) {
                            let ground = laid.heights(x, -y).max().map { $0 - foot }, terrace = landmark.terraces.last { $0.holds(x: x, y: y) }
                            if let highest = body.crossings(x, y).map(\.height).max() {
                                spots += 1
                                if let ground, ground - highest > over { (over, worst) = (ground - highest, (x, y)) }
                                if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) - 0.02 { bare.append((x, y)) }
                            } else if let terrace {
                                if terrace.surface == nil { bare.append((x, y)) }
                            } else if ground == nil {
                                holes.append((x, y))
                            }
                        }
                    }
                    print("DECISION-2399 \(landmark.id) from \(east) \(north) \(name): \(spots) spots, the laid ground \(over) m over their floors at \(worst); \(bare.count) bare \(bare.prefix(4)), \(holes.count) holes \(holes.prefix(4))")
                    XCTAssertGreaterThan(spots, 1_000, landmark.id)
                    XCTAssertLessThan(over, 0, "\(landmark.id) \(name): the laid ground at \(worst)")
                    XCTAssertEqual(bare.count, 0, "\(landmark.id) \(name): cut with nothing over it")
                    XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
                }
            }
        }
    }

    /// The streets for cars: none through a wall, a column or a stair, from
    /// the road's height to a lorry's; under the gateway's lintel and the
    /// bridge's southern stairs that much room or more.
    func testTheStreetsAreClear() throws {
        for site in [Self.village] {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 40
            let (builder, frame) = try Sites.scene(site)
            let bodies = [true, false].map { Solid(site.landmark.model(full: $0)) }
            let foot = max(builder.steadyGround(x: 0, z: 0), site.landmark.baseHeight) - site.landmark.sink
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, room = Float.infinity, under = Set<String>(), touching: [String: Float] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < reach else { continue }
                    streets += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -10...10 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 10)
                            let ground = builder.steadyGround(x: p.x, z: p.z) - foot
                            for body in bodies {
                                guard let above = body.crossings(p.x, -p.z).map(\.height).filter({ $0 > ground + 0.05 }).min() else { continue }
                                under.insert("\(road.kind)")
                                if above - ground < 4.6 || [0.5, 2.5, 4.5].contains(where: { body.holds(p.x, -p.z, ground + $0) }) {
                                    let key = "\(road.kind) near \(Int(p.x)) \(Int(-p.z))"
                                    touching[key] = max(touching[key] ?? 0, half * (1 - abs(Float(across)) / 10))
                                } else {
                                    room = min(room, above - ground)
                                }
                            }
                        }
                    }
                }
            }
            print("DECISION-2399 \(id): of \(streets) stretches of street, under it \(under.sorted()) with \(room) m of room; in the way \(touching)")
            XCTAssertGreaterThan(streets, 3, id)
            XCTAssertEqual(under, [], id)
            if !under.isEmpty { XCTAssertGreaterThan(room, 5.8, id) }
            XCTAssertEqual(touching, [:], "\(id): a street through it")
        }
    }

    /// Of the real buildings only its own are not drawn again, and none of
    /// the others is in it.
    func testTheirNeighboursAreDrawn() throws {
        for site in [Self.village] {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 40
            let (scene, frame) = try Sites.scene(site)
            var builder = scene
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            let body = Solid(site.landmark.model(full: true))
            builder.target = .near
            let placed = Sites.triangles(builder)
            var gone: [String] = [], partly = 0, stays: [(middle: SIMD2<Float>, ring: [Map3DPoint], corners: Int)] = []
            for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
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
                            if !body.crossings(x, -z).isEmpty { on += 1 }
                        }
                    }
                    if Float(on) / Float(max(spots, 1)) < 0.6 { partly += 1 }
                    gone.append("(\(middle.x), \(-middle.z)) \(on) of \(spots) m²")
                    continue
                }
                stays.append((SIMD2(middle.x, -middle.z), ring, ring.filter { !body.crossings($0.x, -$0.z).isEmpty }.count))
            }
            let within = stays.filter { $0.corners > 0 }.map { "\($0.middle) \($0.corners) of \($0.ring.count)" }
            let lost = site.landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0.ring) } }
            print("DECISION-2399 \(id): not drawn \(gone.count), \(partly) of them mostly outside it \(gone); \(stays.count) drawn within \(reach) m, with a corner in it \(within); keeps not there \(lost)")
            XCTAssertEqual(gone.count, 3, "\(id): \(gone)")
            XCTAssertEqual(partly, 0, "\(id): a neighbour not drawn: \(gone)")
            XCTAssertGreaterThanOrEqual(stays.count, 20, id)
            XCTAssertEqual(within, [], "\(id): a neighbour in it")
            XCTAssertEqual(lost.count, 0, "\(id): \(lost)")
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in [Self.village] {
            let (builder, _) = try Sites.scene(site)
            let half = Double(max(site.landmark.size.x, site.landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(site.landmark.model(full: true))
            let standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2399 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(site.landmark.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and no
    /// real line for sale comes near enough to any to move its ground.
    func testTheTrackKeepsClear() throws {
        let railways = try TRADemoTests.railways()
        for site in [Self.village] {
            let id = site.landmark.id
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                let (scene, frame) = try Sites.scene(site)
                var crossed = scene
                let reach = Int(site.landmark.size.x / 2) + 60
                crossed.state.track.trackLines = [(stride(from: -reach, through: reach, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(id), stands, "\(id) \(kind)")
            }
            let (builder, frame) = try Sites.scene(site)
            var nearest: [String: Float] = [:]
            for line in railways.lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, Map3DScene.Builder.distance(.zero, a, b))
                }
            }
            let closest = try XCTUnwrap(nearest.min { $0.value < $1.value })
            print("DECISION-2399 \(id): the nearest real lines, metres from its middle: \(nearest.sorted { $0.value < $1.value }.prefix(4).map { "\($0.key) \($0.value)" })")
            XCTAssertGreaterThan(closest.value, hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 600, "\(id): \(closest)")
        }
    }

    // MARK: -

    /// The four platform edges beside the tracks, west to east: metres
    /// across (east) and along (north) the station's own line, which runs
    /// 4.563° east of north.
    private static let edges: [[SIMD2<Float>]] = [
        [.init(-10.03, -142.9), .init(-10.62, -133), .init(-10.50, -105), .init(-10.00, 1), .init(-9.40, 118), .init(-7.79, 142.9)],
        [.init(-4.01, -142.9), .init(-3.97, -133), .init(-3.79, -105), .init(-4.16, 1), .init(-3.63, 118), .init(-3.54, 142.9)],
        [.init(4.20, -142.9), .init(4.35, -118), .init(4.36, -104), .init(4.04, 1), .init(4.57, 120), .init(4.69, 142.9)],
        [.init(8.74, -142.9), .init(10.55, -118), .init(10.54, -104), .init(10.12, 1), .init(9.63, 120), .init(9.53, 142.9)],
    ]

    /// How far, least and most, every metre of the edge is from the middle
    /// of the nearest track drawn there.
    private static func gaps(from edge: [SIMD2<Float>], to place: Map3DScene.Builder.StationLandmarkPlace) -> ClosedRange<Float> {
        let (sine, cosine): (Float, Float) = (0.0795514, 0.9968308)
        var least = Float.infinity, most: Float = 0
        for (a, b) in zip(edge, edge.dropFirst()) {
            for v in stride(from: a.y, through: b.y, by: 1) {
                let u = a.x + (b.x - a.x) * (v - a.y) / (b.y - a.y)
                let at = Map3DPoint(place.centre.x + u * cosine + v * sine, 0, place.centre.z - (v * cosine - u * sine))
                let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
                (least, most) = (min(least, gap), max(most, gap))
            }
        }
        return least...max(least, most)
    }

    /// Where a landmark stands: its middle, and its foot over the datum.
    private static func stood(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder, _ snapshot: RailwaySnapshot,
                              _ frame: RealWorldFrame) -> (centre: Map3DPoint, foot: Float) {
        if landmark.station != nil {
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            return (place.centre, place.ground)
        }
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), centre = builder.point(x: at.x, y: at.y, height: 0)
        return (centre, builder.drawnGround(x: centre.x, z: centre.z) - landmark.sink)
    }

    /// The scene round a landmark, its ground levelled as the game's is.
    private static func built(_ landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?,
                              railways: RealRailways?) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = 500 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: heights)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planUndergroundExits(snapshot, frame: frame)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realTrackLines = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return (builder, built)
    }

    /// A game with the one station bought from its pin's card.
    private static func alone(_ station: String, in system: String) throws -> GameSession {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station(station, in: system)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
        return session
    }

    /// A new game begun `east` and `north` metres from the landmark.
    private static func world(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
