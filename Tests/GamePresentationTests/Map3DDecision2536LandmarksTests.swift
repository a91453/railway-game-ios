import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2536: the Taichung MRT's Jiude (G15), Taiwan Railway's Toujiacuo
/// and Nankunshen's Daitian Temple, as the studio passed them. The stations:
/// their feet in the ground wherever the game began; on their line's rails,
/// whichever way they are bought, with nothing in the trains' room, their
/// platforms beside the trains and none of the game's own building and
/// platforms in them; room under them for every street. The temple: no
/// footing in the air and the map's ground over no floor of it. Of the real
/// buildings only their own not drawn again, and their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2536LandmarksTests: XCTestCase {
    /// A station, how it is bought, what the studio passed, and the edges of
    /// its platforms beside the tracks, metres east and north of its origin.
    private struct Halt: Sendable {
        let landmark: Map3DLandmarkRegistration
        let name: String
        let system: String
        let triangles: (near: Int, far: Int)
        /// How many of the map's buildings are its own, not drawn again.
        let own: Int
        let edges: [[SIMD2<Float>]]
        /// How far from its middle the streets and buildings are looked at.
        var reach: Float = 95
        /// The most of it cut away for the trains.
        var cut: Float = 0.0001
        /// How far its platforms are from the middle of the track of the
        /// trains that stop at them: what is nearer than a train is wide is
        /// cut away.
        var nearest = Map3DScene.Builder.stationCarHalf - 0.05, furthest: Float = 3.2
    }

    private static let halts = [
        Halt(landmark: Map3DJiudeMRTStation.registration, name: "九德", system: "tmrt", triangles: (5_480, 2_400), own: 4,
             edges: [[.init(-25.85, 13.28), .init(32.11, 51.79)], [.init(-19.95, 4.43), .init(2.68, 19.17), .init(38.07, 42.85)]]),
        Halt(landmark: Map3DToujiacuoTRAStation.registration, name: "頭家厝", system: "tra_sched", triangles: (5_992, 2_600), own: 1,
             edges: [[.init(-17.68, -102.60), .init(8.12, 103.79)], [.init(-7.79, -103.84), .init(5.84, -2.75), .init(17.94, 102.57)]],
             reach: 125),
    ]
    private static let metro = halts.filter { $0.system == "tmrt" }

    // MARK: - Read-only shared worlds and tiles

    private static var sharedWholeTaiwan: GameSession?
    private static var sharedBaseMap: BaseMapTiles?
    private static var sharedFootprints: FootprintTiles?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedWholeTaiwan = nil
            sharedBaseMap = nil
            sharedFootprints = nil
            Temple.kept = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func wholeTaiwan() throws -> GameSession {
        if let sharedWholeTaiwan { return sharedWholeTaiwan }
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        sharedWholeTaiwan = session
        return session
    }

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let sharedBaseMap { return sharedBaseMap }
        let loaded = try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        sharedBaseMap = loaded
        return loaded
    }

    private static func footprintTiles() throws -> FootprintTiles {
        if let sharedFootprints { return sharedFootprints }
        let loaded = try FootprintTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_buildings.pmtiles"), options: .alwaysMapped))
        sharedFootprints = loaded
        return loaded
    }

    // MARK: - The models

    /// Every triangle kept, near and far in one box round the registered
    /// point, on the ground from their feet up; each under its station in the
    /// kit's catalogue; and the light of each after dark.
    func testTheModelsAreTheStudios() throws {
        for halt in Self.halts {
            let landmark = halt.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1)
            XCTAssertEqual(landmark.map, "taiwan", id)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? halt.triangles.near : halt.triangles.far, name)
                for (values, size) in [(model.vertices.map(\.x), landmark.size.x), (model.vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, name)
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.02, name)
                }
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).min()), 0, accuracy: 0.001, name)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, name)

                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(LandmarkMesh.curtain), [Map3DPalette.paneSky], name)
                XCTAssertTrue(model.vertices.allSatisfy { $0.layer != LandmarkMesh.curtain || abs($0.nz) < 0.5 }, "\(name): only upright panes")
                XCTAssertEqual(colours(Map3DVertex.floodlit), Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit), glass = Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)
                print("DECISION-2536 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(glass, 0.003, name)
                XCTAssertGreaterThan(lit, 0.01, name)
                XCTAssertLessThan(lit, 0.4, name)
            }
        }
    }

    // MARK: - Where they stand

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, and each stands on its
    /// line's rails, whole, with room under it for the streets.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        struct Step: Sendable { let halt: Int; let built: Bool; let rails: Float; let share: Float; let least: Float; let street: Float }

        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), tiles = try Self.baseMapTiles()
        let halts = Self.halts, feet = halts.map { Self.feet($0.landmark) }
        let steps = try Self.parallel(halts.count * 16) { job -> Step in
            let (idx, step) = (job / 16, job % 16), landmark = halts[idx].landmark
            let world = try Self.world(landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
            var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            let least = feet[idx].map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
            let roads = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads.map(\.points)
            let street = Map3DWuriStationsTests.inspectStreets(landmark, &builder, place, roads: roads, reach: (halts[idx].reach, halts[idx].reach)).least
            return Step(halt: idx, built: built.contains(landmark.id), rails: place.rails?.drawn ?? .nan, share: place.share, least: least, street: street)
        }
        for (idx, halt) in halts.enumerated() {
            let id = halt.landmark.id, mine = steps.filter { $0.halt == idx }
            let rails = mine.map(\.rails), least = mine.map(\.least).min()!, cut = mine.map(\.share).max()!, street = mine.map(\.street).min()!
            print("DECISION-2536 \(id): feet \(least) m in the ground, \(cut) of it cut away, rails \(rails.min()!)-\(rails.max()!) over its foot, streets \(street) m")
            XCTAssertTrue(mine.allSatisfy(\.built), id)
            XCTAssertFalse(rails.contains { $0.isNaN }, "\(id): no rails under it")
            XCTAssertGreaterThan(rails.min()!, try XCTUnwrap(halt.landmark.station).minRailHeight + 0.2, "\(id): near too low to stand")
            XCTAssertGreaterThan(least, 0.5, "\(id): a foot in the air")
            XCTAssertLessThanOrEqual(cut, halt.cut, "\(id): cut away for the trains")
            XCTAssertGreaterThan(street, 4.6, "\(id): a street without room")
        }
    }

    func testBeforeAnythingIsBought() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for halt in Self.halts {
            try check(halt, "nothing", world: try Self.world(halt.landmark, east: 0, north: 0), heights: heights, railways: railways, bought: false)
        }
    }

    /// Each station by itself, as its pin's card sells it.
    func testBoughtByThemselves() throws {
        for halt in Self.halts {
            let session = try Self.wholeTaiwan().copy()
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(halt.name, in: halt.system)
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: halt.system)), session.message?.text ?? "")
            _ = session.kept()
            try check(halt, "the station alone", world: session.world, heights: session.heights, railways: session.railways, bought: true)
        }
    }

    /// Jiude with the Green Line, in the game of all Taiwan and in
    /// one begun on the line. Taiwan Railway's line is not on sale (decision
    /// 2293); the demo lays it.
    func testWithTheGreenLine() throws {
        let session = try Self.wholeTaiwan().copy()
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: session)
        _ = session.kept()
        let near = try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: near)
        _ = near.kept()
        for (session, label) in [(session, "the Green Line"), (near, "the Green Line, in a game begun on it")] {
            for halt in Self.metro {
                try check(halt, label, world: session.world, heights: session.heights, railways: session.railways, bought: true)
            }
        }
    }

    /// The demo's lines, Taiwan Railway's among them.
    func testInTheDemo() async throws {
        for halt in Self.halts {
            let session = try await Map3DStudioStationPlacementTests.demo(at: halt.name, in: halt.system, laid: true).kept()
            try check(halt, "the demo", world: session.world, heights: session.heights, railways: session.railways, bought: true)
        }
    }

    // MARK: - Nankunshen's Daitian Temple

    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    /// Every triangle kept, near and far in one box, registered at the
    /// studio's origin, the middle of its plan; the gateway 90 m from the
    /// halls in the same model; its light after dark.
    func testTheTempleIsTheStudios() throws {
        let landmark = Temple.landmark, id = landmark.id
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1)
        XCTAssertNil(landmark.station)
        for (full, faces) in [(true, 5_942), (false, 2_604)] {
            let model = landmark.model(full: full), vertices = model.vertices, name = "\(id) \(full ? "near" : "far")"
            XCTAssertEqual(model.indices.count / 3, faces, name)
            for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                XCTAssertEqual(high - low, size, accuracy: 0.02, name)
                XCTAssertEqual((high + low) / 2, 0, accuracy: 0.02, name)
            }
            XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, name)
            XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, name)
            // The gateway to the west, the halls to the east, the forecourt open.
            let body = Solid(model)
            XCTAssertTrue(stride(from: Float(-132), to: -100, by: 1).contains { x in stride(from: Float(-60), to: 60, by: 1).contains { body.holds(x, $0, 8) } }, "\(name): no gateway")
            XCTAssertFalse(stride(from: Float(-85), to: -45, by: 1).contains { x in stride(from: Float(-30), to: 30, by: 1).contains { body.holds(x, $0, 4) } }, "\(name): the forecourt built on")

            func colours(_ layer: Float) -> Set<UInt32> { Set(vertices.filter { $0.layer == layer }.map(\.color)) }
            XCTAssertEqual(colours(LandmarkMesh.curtain), [Map3DPalette.paneSky], name)
            XCTAssertEqual(colours(Map3DVertex.floodlit), Set(landmark.floodlit.map { landmark.palette[$0] }), name)
            let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit), glass = Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)
            print("DECISION-2536 \(name): floodlit \(lit), glass \(glass) of it")
            XCTAssertGreaterThan(lit, 0.01, name)
            XCTAssertLessThan(lit, 0.25, name)
        }
    }

    /// Whichever of the ground's 64 m squares the game began on: every
    /// footing goes down into the drawn ground, and no pane has the ground
    /// over its sill.
    func testTheTempleStandsOnTheGround() throws {
        let cache = try Temple.cache(), landmark = Temple.landmark, half = landmark.size
        var feet: [SIMD3<Float>] = []
        for body in cache.bodies {
            for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 1.3) {
                for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 1.3) {
                    if let bottom = body.crossings(x, y).map(\.height).min(), bottom < 0.7 { feet.append([x, y, bottom]) }
                }
            }
        }
        let sills = Array(Set([true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.layer == LandmarkMesh.curtain }.map { SIMD3($0.x, $0.y, $0.z) } }))
        let spots = feet, water = cache.water, heights = cache.heights
        let starts = try Self.parallel(64) { step -> (foot: Float, buried: Float, bare: SIMD3<Float>, sill: Float) in
            let (builder, _) = try Temple.scene(water: water, heights: heights, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
            let foot = Temple.foot(builder)
            func over(_ spot: SIMD3<Float>) -> Float { builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.z }
            var (buried, bare) = (Float.infinity, SIMD3<Float>.zero)
            for spot in spots where over(spot) < buried { (buried, bare) = (over(spot), spot) }
            return (foot, buried, bare, sills.map { -over($0) }.min() ?? .nan)
        }
        let least = try XCTUnwrap(starts.min { $0.buried < $1.buried }), sill = try XCTUnwrap(starts.map(\.sill).min())
        print("DECISION-2536 \(landmark.id): \(feet.count) footings in 64 beginnings, its foot at \(starts.map(\.foot).min()!) to \(starts.map(\.foot).max()!) m, \(least.buried) m or more in the ground (at \(least.bare)); its lowest pane \(sill) m over it")
        XCTAssertGreaterThan(feet.count, 1_000)
        XCTAssertGreaterThan(least.buried, 0.3, "a footing in the air at \(least.bare)")
        XCTAssertGreaterThan(sill, 0.3, "a pane under the ground")
    }

    /// The ground as the map lays it, its lawns, parks and ponds too, from
    /// 16 beginnings: over no floor of it, no hole beside them.
    func testTheGroundLaidRoundTheTemple() throws {
        let cache = try Temple.cache(), (water, heights, tiles, bodies) = (cache.water, cache.heights, cache.baseMap, Temple.Box(value: cache.bodies)), half = Temple.landmark.size
        let passes = try Self.parallel(16) { index -> (stands: Bool, levels: [(spots: Int, covered: Int, over: Float, worst: SIMD2<Float>, holes: [SIMD2<Float>])]) in
            var (builder, frame) = try Temple.scene(water: water, heights: heights, east: Double(index % 4) * 16, north: Double(index / 4) * 16)
            let stands = builder.addHongKongLandmarks(frame: frame).contains(Temple.landmark.id), foot = Temple.foot(builder)
            builder.nearMeshes = [:]
            builder.target = .near
            builder.addGround(water: false)
            builder.addTerraceBeds()
            _ = builder.addBaseMap(Map3DBaseMap(areas: Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).areas))
            let laid = Tops(builder.nearMeshes.values.flatMap(Temple.corners).filter { $0.contains { abs($0.x) < half.x / 2 + 80 && abs($0.z) < half.y / 2 + 80 } })
            return (stands, bodies.value.map { body in
                var (spots, covered, over, worst, holes) = (0, 0, -Float.infinity, SIMD2<Float>.zero, [SIMD2<Float>]())
                for x in stride(from: -half.x / 2 - 1.77, to: half.x / 2 + 2, by: 0.9) {
                    for y in stride(from: -half.y / 2 - 1.77, to: half.y / 2 + 2, by: 0.9) {
                        let ground = laid.heights(x, -y).max().map { $0 - foot }
                        if let highest = body.crossings(x, y).map(\.height).max() {
                            spots += 1
                            if let ground, ground > highest { covered += 1 }
                            if let ground, ground - highest > over { (over, worst) = (ground - highest, [x, y]) }
                        } else if ground == nil {
                            holes.append([x, y])
                        }
                    }
                }
                return (spots, covered, over, worst, holes)
            })
        }
        for (index, pass) in passes.enumerated() {
            XCTAssertTrue(pass.stands)
            for (level, name) in zip(pass.levels, ["near", "far"]) {
                print("DECISION-2536 \(Temple.landmark.id) beginning \(index) \(name): \(level.covered) of \(level.spots) spots covered, the laid ground \(level.over) m over its floors at \(level.worst); \(level.holes.count) holes \(level.holes.prefix(4))")
                XCTAssertGreaterThan(level.spots, 5_000)
                XCTAssertEqual(level.covered, 0, "\(name): the laid ground at \(level.worst)")
                XCTAssertEqual(level.holes.count, 0, "\(name): no ground")
            }
        }
    }

    /// Of the real buildings only its own are not drawn again, and none of
    /// those drawn has a corner in it.
    func testTheTemplesNeighboursAreDrawn() throws {
        let cache = try Temple.cache(), landmark = Temple.landmark, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40, body = cache.bodies[0]
        var (builder, frame) = cache.scene
        var bare = builder
        bare.target = .near
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        builder.target = .near
        let placed = Temple.triangles(builder), empty = Temple.triangles(bare)
        var gone: [String] = [], stays: [[Map3DPoint]] = []
        for building in Map3DFootprints(tiles: try Self.footprintTiles(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < reach else { continue }
            var alone = builder, before = bare
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            // One the map leaves out of itself is none of its doing.
            guard Temple.triangles(before) > empty else { continue }
            if Temple.triangles(alone) > placed { stays.append(ring) } else { gone.append("(\(middle.x), \(-middle.z)) \(ring.count)") }
        }
        let within = stays.filter { $0.contains { !body.crossings($0.x, -$0.z).isEmpty } }
        let lost = landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) } }
        print("DECISION-2536 \(landmark.id): not drawn \(gone.count) \(gone); \(stays.count) drawn within \(reach) m, \(within.count) with a corner in it; keeps not there \(lost)")
        XCTAssertEqual(gone.count, 2, "\(gone)")
        XCTAssertGreaterThan(stays.count, 5)
        XCTAssertEqual(within.count, 0, "a neighbour in it")
        XCTAssertTrue(lost.isEmpty, "\(lost)")
    }

    /// Of a scene as the game builds it nothing of the map's but the ground
    /// and what lies on it comes through the temple, and no tree or lamp
    /// stands in it; those round it stay.
    func testNothingOfTheMapsStandsInTheTemple() throws {
        let cache = try Temple.cache(), landmark = Temple.landmark, builder = cache.scene.builder, foot = Temple.foot(builder), body = cache.bodies[0]
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                               baseMap: cache.baseMap, cityTiles: [], footprints: try Self.footprintTiles(), heights: cache.heights,
                               landCover: nil, lineBands: nil, railways: nil, temples: nil, water: cache.water)
        let mine = Temple.placed(landmark.model(full: true), east: 0, north: 0, foot: foot), pieces = Temple.Pieces(mine)
        func cell(_ t: [SIMD3<Float>]) -> SIMD3<Int32> {
            let sum: SIMD3<Float> = t[0] + t[1] + t[2], m: SIMD3<Float> = (sum * Float(25.0 / 3)).rounded(.down)
            return SIMD3<Int32>(Int32(m.x), Int32(m.y), Int32(m.z))
        }
        var own = Set<SIMD3<Int32>>()
        for t in mine {
            let c = cell(t)
            for x in Int32(-1)...1 { for y in Int32(-1)...1 { for z in Int32(-1)...1 { own.insert(SIMD3<Int32>(c.x + x, c.y + y, c.z + z)) } } }
        }
        var (others, kept, hits) = (0, 0, [(spot: SIMD3<Float>, over: Float)]())
        for chunk in scene.chunks {
            for at in stride(from: 0, to: chunk.mesh.indices.count - 2, by: 3) {
                let t = (0..<3).map { chunk.mesh.vertices[Int(chunk.mesh.indices[at + $0])] }.map { SIMD3($0.x, -$0.z, $0.y) }
                guard t.contains(where: { abs($0.x) < landmark.size.x / 2 + 20 && abs($0.y) < landmark.size.y / 2 + 20 }) else { continue }
                if own.contains(cell(t)) { kept += 1; continue }
                others += 1
                guard let spot = pieces.pierced(by: t) else { continue }
                let over = spot.z - builder.steadyGround(x: spot.x, z: -spot.y)
                if over > 0.75 { hits.append((spot, over)) }
            }
        }
        let props = scene.chunks.flatMap(\.props).map { SIMD2($0.transform[12], -$0.transform[14]) }, standing = props.filter { !body.crossings($0.x, $0.y).isEmpty }
        print("DECISION-2536 \(landmark.id): \(others) triangles of the map's round it, \(kept) its own, \(hits.count) through it over the ground \(hits.prefix(4)); \(props.count) props, \(standing.count) in it \(standing.prefix(4))")
        XCTAssertGreaterThan(others, 90)
        XCTAssertGreaterThan(kept, 5_300)
        XCTAssertEqual(hits.count, 0, "\(hits.prefix(4))")
        XCTAssertFalse(props.isEmpty)
        XCTAssertTrue(standing.isEmpty, "\(standing)")
    }

    /// No street for cars, as wide as the map draws it, comes into it, and
    /// no real line is near enough to be laid through it when bought.
    func testTheTempleIsClearOfStreetsAndLines() throws {
        let cache = try Temple.cache(), (builder, frame) = cache.scene, foot = Temple.foot(builder), landmark = Temple.landmark
        let map = Map3DBaseMap(tiles: cache.baseMap, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
        var near = 0, touching = Set<String>()
        for road in map.groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < reach else { continue }
                near += 1
                let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                for step in 0...steps {
                    for across in -5...5 {
                        let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 5)
                        let lowest = cache.bodies.compactMap { $0.crossings(p.x, -p.z).map(\.height).min() }.min()
                        if let lowest, lowest + foot - builder.steadyGround(x: p.x, z: p.z) < 4.5 { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                    }
                }
            }
        }
        let degree = 111_319.49, lines = try BundledRealData.railways().lines
        let east = degree * cos(landmark.latitude * .pi / 180)
        var line: Double?
        for point in lines.flatMap(\.points) {
            let (x, y) = ((point.longitude - landmark.longitude) * east, (point.latitude - landmark.latitude) * degree)
            line = min(line ?? .infinity, hypot(x, y))
        }
        print("DECISION-2536 \(landmark.id): \(near) stretches of street round it, touching \(touching.sorted()); the nearest real line \(line ?? .nan) m away")
        XCTAssertGreaterThan(near, 1)
        XCTAssertEqual(touching, [])
        XCTAssertGreaterThan(try XCTUnwrap(line), 2_000)
    }

    /// What the temple's tests share.
    private enum Temple {
        nonisolated static let landmark = Map3DNankunshenDaitianTemple.registration

        struct Box<Value>: @unchecked Sendable { let value: Value }

        /// The map's files, its models, and the ground round it as the game
        /// begins on it.
        final class Cache {
            let water: WaterGrid, heights: HeightGrid, baseMap: BaseMapTiles, bodies: [Solid]
            let scene: (builder: Map3DScene.Builder, frame: RealWorldFrame)

            @MainActor init() throws {
                water = try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
                heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
                baseMap = try Map3DDecision2536LandmarksTests.baseMapTiles()
                bodies = [true, false].map { Solid(landmark.model(full: $0)) }
                scene = try Temple.scene(water: water, heights: heights)
            }
        }

        @MainActor static var kept: Cache?

        @MainActor static func cache() throws -> Cache {
            if let kept { return kept }
            let made = try Cache()
            kept = made
            return made
        }

        nonisolated static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

        /// The scene round it of a game begun so far east and north of it, its
        /// middle at the scene's, the ground as the map draws it.
        nonisolated static func scene(water: WaterGrid, heights: HeightGrid, east: Double = 0, north: Double = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
            let degree = 111_319.49
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree, longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
            let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
            var world = GameWorld.newGame(anchor: anchor, land: [], water: water.cells(frame: start, bounds: GameWorld.newGameBounds))
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            let at = frame.worldPosition(ofLandmark: landmark.id, latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                             region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                             world: world, heights: heights)
            builder.state.water.grid = water
            builder.keepLevelledSitesDry(frame: frame, under: snapshot)
            builder.levelGround(under: snapshot)
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.planLandmarkTerraces(snapshot, frame: frame)
            builder.populateTrackLinesForClearance(snapshot)
            return (builder, frame)
        }

        /// `model`'s triangles as it is laid, metres east, north and up.
        nonisolated static func placed(_ model: LandmarkMesh, east: Float, north: Float, foot: Float) -> [[SIMD3<Float>]] {
            stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
                (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { SIMD3($0.x + east, $0.y + north, $0.z + foot) }
            }
        }

        nonisolated static func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }

        nonisolated static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
                (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
            }
        }

        /// Triangles found by the 8 m squares of the plan they are over, and
        /// whether another goes through one of them.
        struct Pieces: Sendable {
            let triangles: [[SIMD3<Float>]]
            private var cells: [SIMD2<Int32>: [Int]] = [:]

            init(_ triangles: [[SIMD3<Float>]]) {
                self.triangles = triangles
                for (index, t) in triangles.enumerated() { for cell in Self.cells(t) { cells[cell, default: []].append(index) } }
            }

            private static func cells(_ t: [SIMD3<Float>]) -> [SIMD2<Int32>] {
                func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }
                let (xs, ys) = (t.map(\.x), t.map(\.y))
                return (cell(xs.min()!)...cell(xs.max()!)).flatMap { x in (cell(ys.min()!)...cell(ys.max()!)).map { SIMD2(x, $0) } }
            }

            /// The highest point where a side of `t` goes through one of these, or
            /// one of theirs through `t`, a centimetre or more past each face.
            func pierced(by t: [SIMD3<Float>]) -> SIMD3<Float>? {
                let low = pointwiseMin(pointwiseMin(t[0], t[1]), t[2]), high = pointwiseMax(pointwiseMax(t[0], t[1]), t[2])
                var seen = Set<Int>(), best: SIMD3<Float>?
                for cell in Self.cells(t) {
                    for index in cells[cell] ?? [] where seen.insert(index).inserted {
                        let other = triangles[index]
                        let bottom = pointwiseMin(pointwiseMin(other[0], other[1]), other[2]), top = pointwiseMax(pointwiseMax(other[0], other[1]), other[2])
                        guard all(bottom .<= high), all(low .<= top) else { continue }
                        for k in 0..<3 {
                            for spot in [Self.through(t[k], t[(k + 1) % 3], other), Self.through(other[k], other[(k + 1) % 3], t)] {
                                if let spot, spot.z > best?.z ?? -.infinity { best = spot }
                            }
                        }
                    }
                }
                return best
            }

            private static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
                [a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x]
            }

            private static func through(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ t: [SIMD3<Float>]) -> SIMD3<Float>? {
                let whole = cross(t[1] - t[0], t[2] - t[0]), size = (whole * whole).sum().squareRoot()
                guard size > 1e-5 else { return nil }
                let face: SIMD3<Float> = whole / size, start: SIMD3<Float> = (from - t[0]) * face, end: SIMD3<Float> = (to - t[0]) * face, a = start.sum(), b = end.sum()
                guard min(a, b) < -0.01, max(a, b) > 0.01 else { return nil }
                let spot = from + (to - from) * (a / (a - b))
                for k in 0..<3 {
                    let side: SIMD3<Float> = t[(k + 1) % 3] - t[k], inward = cross(face, side), length = (inward * inward).sum().squareRoot()
                    let from: SIMD3<Float> = (spot - t[k]) * inward
                    guard length > 1e-5, from.sum() / length > 0.01 else { return nil }
                }
                return spot
            }
        }
    }

    // MARK: - One station in one game

    private func check(_ halt: Halt, _ label: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?, bought: Bool) throws {
        let landmark = halt.landmark, name = "\(landmark.id), \(label)"
        let snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        let rails = place.rails?.drawn ?? .nan
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: at.x, y: at.y, height: 0)
        let depth = Self.feet(landmark).map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        let gaps = halt.edges.map { Self.gaps(from: $0, to: place) }
        print("DECISION-2536 \(name): rails \(rails - landmark.sink) m over the street, \(rails) over its foot, cut \(place.share), moved \(place.centre.x - origin.x) \(origin.z - place.centre.z), feet \(depth) m in the ground, the platforms \(gaps) m from their tracks' middles")
        XCTAssertLessThanOrEqual(place.share, halt.cut, "\(name): cut away for the trains")
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.01, "\(name): m² in the trains' room")
        }
        XCTAssertGreaterThan(depth, 0.5, "\(name): a foot in the air")
        XCTAssertLessThanOrEqual(hypot(place.centre.x - origin.x, place.centre.z - origin.z), (landmark.station?.maxShift ?? 0) + 0.01, "\(name): moved across")
        for gap in gaps { XCTAssertGreaterThan(gap.lowerBound, halt.nearest, "\(name): a train against the platform") }
        XCTAssertLessThan(gaps.map(\.upperBound).min()!, halt.furthest, "\(name): no platform beside a train")

        // The game's station it stands for: its own, and none beside it.
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        XCTAssertEqual(games.map(\.name), bought ? [halt.name] : [], name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            if place.rails == nil { continue }
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")

        // The streets under it, and the real buildings round it.
        let roads = Map3DBaseMap(tiles: try Self.baseMapTiles(), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads.map(\.points)
        let (under, least) = Map3DWuriStationsTests.inspectStreets(landmark, &builder, place, roads: roads, reach: (halt.reach, halt.reach))
        let buildings = Map3DFootprints(tiles: try Self.footprintTiles(), frame: frame, region: builder.region).buildings
        let (gone, drawn, _) = Map3DWuriStationsTests.inspectBuildings(landmark, &builder, place, frame, buildings: buildings, limit: halt.reach + 55)
        let through = Self.neighbours(buildings, through: landmark, place, builder, within: halt.reach + 55)
        print("DECISION-2536 \(name): streets under it at \(under) places, \(least) m; buildings gone \(gone), drawn \(drawn), through it \(through)")
        XCTAssertGreaterThan(least, 4.6, "\(name): a street without room")
        XCTAssertEqual(through, [], "\(name): a building in it")
        XCTAssertGreaterThan(drawn, 20, name)
        XCTAssertEqual(gone.count, halt.own, "\(name): \(gone)")
        for spot in landmark.keeps {
            let kept = buildings.compactMap { building -> SIMD2<Float>? in
                let ring = building.rings[0].map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x - origin.x, origin.z - $0.z) }
                return Map3DWuriStationsTests.inside(SIMD2(spot.east, spot.north), ring) ? ring.reduce(.zero, +) / Float(ring.count) : nil
            }
            XCTAssertEqual(kept.count, 1, "\(name): no neighbour at \(spot)")
            XCTAssertFalse(kept.contains { gone.contains($0) }, "\(name): the neighbour at \(spot) not drawn")
        }
    }

    /// The middles of the `buildings` whose drawn walls or roofs go through
    /// the station, near or far: one under the edge of its roof does not.
    nonisolated private static func neighbours(_ buildings: [Map3DFootprints.Building], through landmark: Map3DLandmarkRegistration,
                                               _ place: Map3DScene.Builder.StationLandmarkPlace, _ builder: Map3DScene.Builder, within reach: Float) -> [String] {
        func solid(_ mesh: Map3DMesh) -> [[SIMD3<Float>]] { Temple.corners(of: mesh).map { $0.map { SIMD3($0.x, -$0.z, $0.y) } } }
        let pieces = [true, false].map { Temple.Pieces(solid(place.mesh(landmark.model(full: $0)))) }
        var empty = builder
        empty.nearMeshes = [:]
        empty.target = .near
        var found: [String] = []
        for building in buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count)) - place.centre
            guard abs(middle.x) < reach, abs(middle.z) < reach else { continue }
            var alone = empty
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            let walls = alone.nearMeshes.values.flatMap(solid)
            if let spot = walls.lazy.compactMap({ wall in pieces.lazy.compactMap { $0.pierced(by: wall) }.first }).first {
                found.append("(\(middle.x), \(-middle.z)) \(building.storeys) storeys, at \(spot.x - place.centre.x) \(spot.y + place.centre.z) \(spot.z - place.ground)")
            }
        }
        return found
    }

    nonisolated private static func feet(_ landmark: Map3DLandmarkRegistration) -> [Map3DVertex] {
        [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
    }

    nonisolated private static func gaps(from edge: [SIMD2<Float>], to place: Map3DScene.Builder.StationLandmarkPlace) -> ClosedRange<Float> {
        var least = Float.infinity, most: Float = 0
        for (a, b) in zip(edge, edge.dropFirst()) {
            let len = hypot(b.x - a.x, b.y - a.y)
            for step in 0...Int(len) {
                let p = a + (b - a) * (Float(step) / len), at = Map3DPoint(place.centre.x + p.x, 0, place.centre.z - p.y)
                let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
                (least, most) = (min(least, gap), max(most, gap))
            }
        }
        return least...max(least, most)
    }

    nonisolated private static func built(
        _ landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil, shared: Map3DSharedBuild? = nil
    ) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try frame ?? XCTUnwrap(RealWorldFrame(world: world)), snapshot = snapshot ?? world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: heights)
        if let shared { builder.shared = shared }
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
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

    nonisolated private static func world(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }

    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        try Map3DWuriStationsTests.parallel(count, work)
    }
}
