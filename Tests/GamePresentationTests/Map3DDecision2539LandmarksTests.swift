import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2539: the Control Yuan, Zhongshan Hall, the Shilin Official
/// Residence, the Museum of Contemporary Art and the Executive Yuan in Taipei,
/// from the author's models: where they were surveyed; wherever the game began,
/// on the whole island's map too, no footing in the air, no pane under the
/// ground; of the real buildings only their own not drawn again; clear of the
/// streets, of one another and of the landmarks beside them; nothing of the
/// map's coming through them; on the same foot with the real lines round them
/// bought; their light after dark. (`Map3DLandmarkRegistryTests` holds their
/// hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2539LandmarksTests: XCTestCase {
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private struct Place: Sendable {
        let landmark: Map3DLandmarkRegistration
        /// The middle of its footprint as surveyed, where it is registered.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// How many of the map's buildings are its own (the Control Yuan's: its
        /// two; Zhongshan Hall's: itself and the underground mall beside it).
        let own: Int
        /// How deep its shallowest footing is in the drawn ground at least.
        let buried: Float
        var id: String { landmark.id }
    }

    private nonisolated static let control = Place(landmark: Map3DControlYuan.registration, latitude: 25.04484, longitude: 121.52049, near: 7_994, far: 3_508, own: 2, buried: 0.3)
    private nonisolated static let hall = Place(landmark: Map3DTaipeiZhongshanHall.registration, latitude: 25.043325615857732, longitude: 121.50960309211676, near: 5_972, far: 2_610, own: 2, buried: 0.5)
    private nonisolated static let residence = Place(landmark: Map3DShilinResidence.registration, latitude: 25.09301120647718, longitude: 121.5323995399531, near: 5_496, far: 2_400, own: 1, buried: 0.5)
    private nonisolated static let museum = Place(landmark: Map3DTaipeiMOCA.registration, latitude: 25.050777, longitude: 121.519014, near: 5_996, far: 2_638, own: 1, buried: 0.3)
    private nonisolated static let executive = Place(landmark: Map3DExecutiveYuan.registration, latitude: 25.046314874161073, longitude: 121.52095760305704, near: 5_986, far: 2_630, own: 1, buried: 0.5)
    private nonisolated static let places = [control, hall, residence, museum, executive]

    // MARK: - Read-only shared fixtures (decisions 2467 and 2469)

    private struct Box<Value>: @unchecked Sendable { let value: Value }

    private final class Results<Value>: @unchecked Sendable {
        let lock = NSLock()
        var next = 0, made: [Value?], failure: (any Error)?
        init(_ count: Int) { made = Array(repeating: nil, count: count) }
    }

    /// `work` for each index on four threads at most, 16 MB of stack each.
    private nonisolated static func parallel<Value>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> Value) throws -> [Value] {
        let state = Results<Value>(count), group = DispatchGroup()
        for _ in 0..<min(count, max(1, min(ProcessInfo.processInfo.activeProcessorCount, 4))) {
            group.enter()
            let thread = Thread {
                defer { group.leave() }
                while let index = state.lock.withLock({ () -> Int? in
                    guard state.failure == nil, state.next < count else { return nil }
                    defer { state.next += 1 }
                    return state.next
                }) {
                    do {
                        let value = try work(index)
                        state.lock.withLock { state.made[index] = value }
                    } catch {
                        state.lock.withLock { state.failure = error }
                    }
                }
            }
            thread.stackSize = 16 << 20
            thread.start()
        }
        group.wait()
        if let failure = state.failure { throw failure }
        return state.made.map { $0! }
    }

    /// The map's files, and of each place its models, the ground round it as
    /// the game begins on it, and the real map there.
    private final class Cache {
        let water: WaterGrid, heights: HeightGrid, baseMap: BaseMapTiles, footprints: FootprintTiles
        let bodies: [[Solid]]
        let scenes: [(builder: Map3DScene.Builder, frame: RealWorldFrame)]
        /// The whole island's map, whose metres are 1.1% longer in Taipei.
        let island: GameWorld
        let maps: [Map3DBaseMap]

        init() throws {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("RailwayGameApp/Resources")
            func file(_ path: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(path), options: .alwaysMapped) }
            let water = try WaterGrid(data: file("RealWorld/taiwan_water.json")), heights = try HeightGrid(data: file("RealWorld/taiwan_heights.dat"))
            let tiles = try BaseMapTiles(data: file("BaseMap/taiwan.pmtiles"), cities: [])
            (self.water, self.heights, baseMap) = (water, heights, tiles)
            footprints = try FootprintTiles(data: file("BaseMap/taiwan_buildings.pmtiles"), cities: [])
            var island = GameWorld.newWholeTaiwanGame()
            try island.mapGround()
            self.island = island
            bodies = places.map { place in [true, false].map { Solid(place.landmark.model(full: $0)) } }
            let made = try parallel(places.count) { index in
                let (builder, frame) = try scene(places[index], water: water, heights: heights)
                let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
                return Box(value: (builder, frame, map.cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))))
            }
            scenes = made.map { ($0.value.0, $0.value.1) }
            maps = made.map(\.value.2)
        }
    }

    private static var kept: Cache?

    private static func cache() throws -> Cache {
        if let kept { return kept }
        let made = try Cache()
        kept = made
        return made
    }

    override class func tearDown() {
        MainActor.assumeIsolated { kept = nil }
        super.tearDown()
    }

    // MARK: -

    /// Every triangle kept, near and far in one box, registered at the
    /// middle of its plan.
    func testTheyStandAsSurveyed() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(landmark.latitude, place.latitude, id)
            XCTAssertEqual(landmark.longitude, place.longitude, id)
            for (full, faces) in [(true, place.near), (false, place.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    // The Residence's plan is 0.08 m off its origin.
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.11, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on: every
    /// footing goes down into the drawn ground, and no pane has the ground
    /// over its sill.
    func testTheyStandOnTheGround() throws {
        let cache = try Self.cache(), water = cache.water, heights = cache.heights
        for (index, place) in Self.places.enumerated() {
            let landmark = place.landmark, half = landmark.size
            var feet: [SIMD3<Float>] = []
            for body in cache.bodies[index] {
                for x in stride(from: -half.x / 2 + 0.1, to: half.x / 2, by: 1.3) {
                    for y in stride(from: -half.y / 2 + 0.1, to: half.y / 2, by: 1.3) {
                        if let bottom = body.crossings(x, y).map(\.height).min(), bottom < 0.7 { feet.append([x, y, bottom]) }
                    }
                }
            }
            let panes = Set([true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.layer == LandmarkMesh.curtain }.map { SIMD3($0.x, $0.y, $0.z) } })
            let spots = feet, sills = Array(panes), whole = cache.island
            let starts = try Self.parallel(65) { step -> (foot: Float, buried: Float, bare: SIMD3<Float>, sill: Float, low: SIMD3<Float>) in
                let (builder, _) = step < 64 ? try Self.scene(place, water: water, heights: heights, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
                    : try Self.scene(place, water: water, heights: heights, played: whole)
                let foot = Self.foot(place, builder)
                func over(_ spot: SIMD3<Float>) -> Float { builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.z }
                var (buried, bare, sill, low) = (Float.infinity, SIMD3<Float>.zero, Float.infinity, SIMD3<Float>.zero)
                for spot in spots where over(spot) < buried { (buried, bare) = (over(spot), spot) }
                for spot in sills where -over(spot) < sill { (sill, low) = (-over(spot), spot) }
                return (foot, buried, bare, sill, low)
            }
            let least = try XCTUnwrap(starts.min { $0.buried < $1.buried }), sill = try XCTUnwrap(starts.min { $0.sill < $1.sill })
            XCTAssertEqual(sills.isEmpty, landmark.glass.isEmpty, place.id)
            print("DECISION-2539 \(place.id): \(feet.count) footings in 64 beginnings and on the whole island, its foot at \(starts.map(\.foot).min()!) to \(starts.map(\.foot).max()!) m, \(least.buried) m or more in the ground (at \(least.bare)); its lowest pane \(sill.sill) m over it (at \(sill.low))")
            XCTAssertGreaterThan(feet.count, 60, place.id)
            // The Residence's ground is level at 18.8 m wherever the game began.
            if place.id == Self.residence.id { for start in starts { XCTAssertEqual(start.foot, 18.8 - landmark.sink, accuracy: 0.001, place.id) } }
            XCTAssertGreaterThan(least.buried, place.buried, "\(place.id): a footing in the air at \(least.bare)")
            XCTAssertGreaterThan(sill.sill, 0, "\(place.id): a pane under the ground at \(sill.low)")
        }
    }

    /// The ground as the map lays it, its lawns, parks and ponds too, from
    /// several beginnings: over no floor of theirs, no hole beside them.
    func testTheLaidGround() throws {
        let cache = try Self.cache(), (water, heights, tiles, bodies) = (cache.water, cache.heights, cache.baseMap, Box(value: cache.bodies))
        let begun = [(0.0, 0.0), (24, 40), (48, 16)]
        let passes = try Self.parallel(Self.places.count * begun.count) { index -> (stands: Bool, levels: [(spots: Int, covered: Int, over: Float, worst: SIMD2<Float>, holes: [SIMD2<Float>])]) in
            let which = index / begun.count, place = Self.places[which], half = place.landmark.size, (east, north) = begun[index % begun.count]
            var (builder, frame) = try Self.scene(place, water: water, heights: heights, east: east, north: north)
            let stands = builder.addHongKongLandmarks(frame: frame).contains(place.id), foot = Self.foot(place, builder)
            builder.nearMeshes = [:]
            builder.target = .near
            builder.addGround(water: false)
            builder.addTerraceBeds()
            _ = builder.addBaseMap(Map3DBaseMap(areas: Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).areas))
            let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < half.x / 2 + 80 && abs($0.z) < half.y / 2 + 80 } })
            return (stands, bodies.value[which].map { body in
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
            let id = Self.places[index / begun.count].id
            XCTAssertTrue(pass.stands, id)
            for (level, name) in zip(pass.levels, ["near", "far"]) {
                print("DECISION-2539 \(id) from \(begun[index % begun.count]) \(name): \(level.covered) of \(level.spots) spots covered, the laid ground \(level.over) m over their floors at \(level.worst); \(level.holes.count) holes \(level.holes.prefix(4))")
                XCTAssertGreaterThan(level.spots, 500, id)
                XCTAssertLessThan(level.over, 0.2, "\(id) \(name): the laid ground at \(level.worst)")
                XCTAssertLessThan(level.covered, 4, "\(id) \(name): the laid ground at \(level.worst)")
                XCTAssertEqual(level.holes.count, 0, "\(id) \(name): no ground")
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, every one
    /// each was told to leave stands, and none of those drawn has a corner in
    /// it: in a game begun there, and on the whole island's map, where the
    /// buildings are 1.1% larger than the models.
    func testTheirNeighboursAreDrawn() throws {
        let cache = try Self.cache()
        for (index, whole) in Self.places.indices.flatMap({ [($0, false), ($0, true)] }) {
            let place = Self.places[index], on = whole ? "on the whole island" : "begun there"
            let landmark = place.landmark, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40, body = cache.bodies[index][0]
            var (builder, frame) = whole ? try Self.scene(place, water: cache.water, heights: cache.heights, played: cache.island) : cache.scenes[index]
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(place.id))
            builder.target = .near
            let placed = Self.triangles(builder), empty = Self.triangles(bare)
            // The other landmarks, metres east and north of it.
            let others = Map3DLandmarkRegistry.landmarks.filter { $0.map == landmark.map && $0.id != place.id }.map { other in
                (x: Float((other.longitude - landmark.longitude) * 111_319.49 * cos(landmark.latitude * .pi / 180)),
                 y: Float((other.latitude - landmark.latitude) * 110_774), size: other.size)
            }.filter { hypot($0.x, $0.y) < 400 }
            var gone: [String] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: cache.footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                // One the map leaves out of itself is none of its doing.
                guard Self.triangles(before) > empty else { continue }
                if Self.triangles(alone) > placed {
                    stays.append(ring)
                } else if others.contains(where: { abs(middle.x - $0.x) < $0.size.x / 2 && abs(-middle.z - $0.y) < $0.size.y / 2 }) {
                    // Another landmark's own.
                    continue
                } else {
                    gone.append("(\(middle.x), \(-middle.z))")
                }
            }
            // On the whole island's map a neighbour against a wall may come
            // less than half a metre into it.
            func isIn(_ p: Map3DPoint) -> Bool {
                let moves: [(Float, Float)] = whole ? [(0, 0), (0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5), (0.35, 0.35), (-0.35, 0.35), (0.35, -0.35), (-0.35, -0.35)] : [(0, 0)]
                return moves.allSatisfy { !body.crossings(p.x + $0.0, -p.z + $0.1).isEmpty }
            }
            let touching = stays.flatMap { $0.filter { !body.crossings($0.x, -$0.z).isEmpty } }
            let within = stays.filter { $0.contains(where: isIn) }
            let lost = landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) } }
            print("DECISION-2539 \(place.id) \(on): not drawn \(gone.count) \(gone); \(stays.count) drawn within \(reach) m, \(within.count) with a corner in it, \(touching.map { "(\($0.x), \(-$0.z))" }) in its outline; keeps not there \(lost)")
            XCTAssertEqual(gone.count, place.own, "\(place.id) \(on)")
            XCTAssertGreaterThan(stays.count, landmark.keeps.count, "\(place.id) \(on)")
            XCTAssertEqual(within.count, 0, "\(place.id) \(on): a neighbour in it")
            XCTAssertTrue(lost.isEmpty, "\(place.id) \(on): \(lost)")
            if place.id == Self.hall.id {
                // The office tower of sixteen storeys between it and the mall.
                XCTAssertTrue(stays.contains { Map3DScene.Builder.comes(Map3DPoint(-29.3, 0, -103.9), within: 0.05, of: $0) }, "\(on): the office tower is gone too")
            }
        }
    }

    /// Of a scene as the game builds it, the real buildings and the streets
    /// with it, nothing but the ground and what lies on it comes through
    /// them.
    func testNothingOfTheMapsComesThroughThem() throws {
        let cache = try Self.cache(), (water, heights, tiles, footprints) = (cache.water, cache.heights, cache.baseMap, cache.footprints)
        let builders = Box(value: cache.scenes.map(\.builder))
        let passes = try Self.parallel(Self.places.count) { index -> (others: Int, own: Int, hits: [(spot: SIMD3<Float>, over: Float)]) in
            let place = Self.places[index], landmark = place.landmark, builder = builders.value[index], foot = Self.foot(place, builder)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: tiles, cityTiles: [], footprints: footprints, heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: water)
            let mine = Self.placed(landmark.model(full: true), east: 0, north: 0, foot: foot), pieces = Pieces(mine)
            func cell(_ t: [SIMD3<Float>]) -> SIMD3<Int32> {
                let sum: SIMD3<Float> = t[0] + t[1] + t[2], m: SIMD3<Float> = (sum * Float(25.0 / 3)).rounded(.down)
                return SIMD3<Int32>(Int32(m.x), Int32(m.y), Int32(m.z))
            }
            var own = Set<SIMD3<Int32>>()
            for t in mine {
                let c = cell(t)
                for x in Int32(-1)...1 { for y in Int32(-1)...1 { for z in Int32(-1)...1 { own.insert(SIMD3<Int32>(c.x + x, c.y + y, c.z + z)) } } }
            }
            var (others, hits, kept) = ([[SIMD3<Float>]](), [(spot: SIMD3<Float>, over: Float)](), 0)
            for chunk in scene.chunks {
                for at in stride(from: 0, to: chunk.mesh.indices.count - 2, by: 3) {
                    let t = (0..<3).map { chunk.mesh.vertices[Int(chunk.mesh.indices[at + $0])] }.map { SIMD3($0.x, -$0.z, $0.y) }
                    guard t.contains(where: { abs($0.x) < landmark.size.x / 2 + 20 && abs($0.y) < landmark.size.y / 2 + 20 }) else { continue }
                    if own.contains(cell(t)) { kept += 1 } else { others.append(t) }
                }
            }
            for t in others {
                guard let spot = pieces.pierced(by: t) else { continue }
                let over = spot.z - builder.steadyGround(x: spot.x, z: -spot.y)
                if over > 0.75 { hits.append((spot, over)) }
            }
            return (others.count, kept, hits)
        }
        for (place, pass) in zip(Self.places, passes) {
            print("DECISION-2539 \(place.id): \(pass.others) triangles of the map's round it, \(pass.own) its own, \(pass.hits.count) through it over the ground \(pass.hits.prefix(4))")
            XCTAssertGreaterThan(pass.others, 30, place.id)
            XCTAssertGreaterThan(pass.own, place.near * 9 / 10, place.id)
            XCTAssertEqual(pass.hits.count, 0, "\(place.id): \(pass.hits.prefix(4))")
        }
    }

    /// None stands in another landmark, nor another in it: the Executive Yuan
    /// and the Control Yuan are over the road from each other, the Jinan Church
    /// behind the Control Yuan.
    func testTheyKeepClearOfTheLandmarksBesideThem() throws {
        let cache = try Self.cache()
        for (index, place) in Self.places.enumerated() {
            let frame = cache.scenes[index].frame, metre = Double(WorldCoordinate.unitsPerMetre), half = place.landmark.size
            let here = frame.worldPosition(latitude: place.landmark.latitude, longitude: place.landmark.longitude)
            var beside: [(id: String, east: Float, north: Float, body: Solid)] = []
            func add(_ id: String, _ latitude: Double, _ longitude: Double, _ model: () -> LandmarkMesh) {
                let at = frame.worldPosition(latitude: latitude, longitude: longitude)
                let east = Float((at.x - here.x) / metre), north = Float((here.y - at.y) / metre)
                if hypot(east, north) < 600 { beside.append((id, east, north, Solid(model()))) }
            }
            for other in Map3DLandmarkRegistry.landmarks where other.map == "taiwan" && other.id != place.id {
                add(other.id, other.latitude, other.longitude) { other.model(full: true) }
            }
            for other in Map3DTaipeiLandmark.allCases {
                // Turned as it stands, in metres east, north and up.
                add("\(other)", other.latitude, other.longitude) {
                    var model = other.model(full: true)
                    let turn = other.rotation * .pi / 180, c = cos(turn), s = sin(turn)
                    for k in model.vertices.indices { (model.vertices[k].x, model.vertices[k].y) = (model.vertices[k].x * c - model.vertices[k].y * s, model.vertices[k].x * s + model.vertices[k].y * c) }
                    return model
                }
            }
            for other in beside {
                var shared = 0
                for x in stride(from: -half.x / 2, through: half.x / 2, by: 0.7) {
                    for y in stride(from: -half.y / 2, through: half.y / 2, by: 0.7) {
                        if !cache.bodies[index][0].crossings(x, y).isEmpty, !other.body.crossings(x - other.east, y - other.north).isEmpty { shared += 1 }
                    }
                }
                XCTAssertEqual(shared, 0, "\(place.id) and \(other.id)")
            }
            print("DECISION-2539 \(place.id): beside it \(beside.map { "\($0.id) \(Int(hypot($0.east, $0.north))) m" })")
        }
        for (place, id) in [(Self.executive, Self.control.id), (Self.control, "tpe-church-jinan")] {
            let other = try XCTUnwrap(Map3DLandmarkRegistry.registration(id)), degree = 111_319.49
            let apart = hypot((other.latitude - place.landmark.latitude) * degree, (other.longitude - place.landmark.longitude) * degree * cos(other.latitude * .pi / 180))
            XCTAssertLessThan(apart, 200, "the measure: \(id) stands by \(place.id)")
        }
    }

    /// The real lines round them bought and laid, Taipei's in tunnels under
    /// them too: each still stands, on the foot it stood on before, its
    /// footings in the ground and no track in the open through it.
    func testTheyStandAsBeforeWithTheLinesBought() async throws {
        let cache = try Self.cache()
        for (name, latitude, longitude, reach, places) in [("Taipei", 25.0600, 121.5250, 5_000.0, Self.places)] {
            let begun = try Self.world(latitude: latitude, longitude: longitude, water: cache.water)
            var world = begun
            world.setUnlimitedFunds(true)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.news.isDemo = true
            session.railways = try TRADemoTests.railways()
            session.water = cache.water
            session.heights = cache.heights
            let middle = try XCTUnwrap(RealWorldFrame(world: session.world)).worldPosition(latitude: latitude, longitude: longitude), half = reach * Double(WorldCoordinate.unitsPerMetre)
            let outcome = await session.layDemoRealLines(in: WorldRegion(minX: middle.x - half, minY: middle.y - half, maxX: middle.x + half, maxY: middle.y + half),
                                                         routes: .max, anyWidth: true, only: nil)
            XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
            for place in places {
                let (before, _) = try Self.scene(place, water: cache.water, heights: cache.heights, played: begun)
                var (after, frame) = try Self.scene(place, water: cache.water, heights: cache.heights, played: session.world)
                XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(place.id), "\(place.id): gone with the lines laid")
                let foot = Self.foot(place, after), stood = Self.foot(place, before), body = Solid(place.landmark.model(full: true))
                var least = Float.infinity
                for vertex in place.landmark.model(full: true).vertices where vertex.z < 0.01 { least = min(least, after.steadyGround(x: vertex.x, z: -vertex.y) - foot) }
                let lines = after.state.track.trackLines
                let nearest = lines.flatMap { line in zip(line.points, line.points.dropFirst()).map { ($0, $1, line.kind) } }
                    .map { (Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)), "\($2)") }.min { $0.0 < $1.0 }
                print("DECISION-2539 \(place.id), \(outcome?.lines ?? 0) lines laid round \(name): its foot at \(foot) m, \(stood) before, \(least) m or more in the ground; the nearest track \(nearest.map { "\($0)" } ?? "none")")
                XCTAssertEqual(foot, stood, accuracy: 0.15, "\(place.id): moved with the lines laid")
                XCTAssertGreaterThan(least, place.buried, place.id)
                for line in lines where line.kind != .tunnel {
                    XCTAssertTrue(line.points.allSatisfy { body.crossings($0.x, -$0.z).isEmpty }, "\(place.id): a track in it")
                }
            }
        }
    }

    /// No street for cars, as wide as the map draws it, comes into any:
    /// nothing of theirs is less than 4.5 m over one.
    func testTheStreetsAreClear() throws {
        let cache = try Self.cache()
        for (index, place) in Self.places.enumerated() {
            let builder = cache.scenes[index].builder, foot = Self.foot(place, builder)
            let reach = hypot(place.landmark.size.x, place.landmark.size.y) / 2 + 40
            var near = 0, touching = Set<String>()
            for road in cache.maps[index].groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < reach else { continue }
                    near += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -5...5 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 5)
                            let lowest = cache.bodies[index].compactMap { $0.crossings(p.x, -p.z).map(\.height).min() }.min()
                            if let lowest, lowest + foot - builder.steadyGround(x: p.x, z: p.z) < 4.5 { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            print("DECISION-2539 \(place.id): \(near) stretches of street round it, touching \(touching.sorted())")
            // The Residence stands in its garden, off every street.
            if place.id != Self.residence.id { XCTAssertGreaterThan(near, 1, place.id) }
            XCTAssertEqual(touching, [], place.id)
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let cache = try Self.cache(), (water, heights, tiles) = (cache.water, cache.heights, cache.baseMap)
        let builders = Box(value: cache.scenes.map(\.builder))
        let props = try Self.parallel(Self.places.count) { index -> [SIMD2<Float>] in
            let builder = builders.value[index]
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: tiles, cityTiles: [], heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: water)
            return scene.chunks.flatMap(\.props).map { [$0.transform[12], -$0.transform[14]] }
        }
        for (index, place) in Self.places.enumerated() {
            let standing = props[index].filter { !cache.bodies[index][0].crossings($0.x, $0.y).isEmpty }
            print("DECISION-2539 \(place.id): \(props[index].count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(place.id): \(standing)")
            XCTAssertFalse(props[index].isEmpty, "\(place.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        let cache = try Self.cache()
        for (index, place) in Self.places.enumerated() {
            let (builder, frame) = cache.scenes[index]
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = builder
                crossed.state.track.trackLines = [(stride(from: -200, through: 200, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(place.id), stands, "\(place.id) \(kind)")
            }
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for place in Self.places {
            let landmark = place.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(place.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                func painted(_ slots: Set<Int>) -> Set<UInt32> { Set(slots.map { landmark.palette[$0] }) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), painted(landmark.floodlit), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), painted(landmark.glass), name)
                let lit = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit), glass = Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)
                print("DECISION-2539 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(lit, 0.005, name)
                XCTAssertGreaterThan(glass, 0.01, name)
                // The Control Yuan's is the stone between its bricks, much of
                // it inside its walls.
                XCTAssertLessThan(lit, place.id == Self.control.id ? 0.4 : 0.05, name)
            }
        }
    }

    // MARK: -

    private nonisolated static func foot(_ place: Place, _ builder: Map3DScene.Builder) -> Float {
        max(builder.steadyGround(x: 0, z: 0), place.landmark.baseHeight) - place.landmark.sink
    }

    /// A new game begun there, its ground mapped.
    private nonisolated static func world(latitude: Double, longitude: Double, water: WaterGrid) throws -> GameWorld {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        var world = GameWorld.newGame(anchor: anchor, land: [], water: water.cells(frame: start, bounds: GameWorld.newGameBounds))
        try world.mapGround()
        return world
    }

    /// The scene round one of a game begun so far east and north of it, its
    /// middle at the scene's, the ground as the map draws it.
    private nonisolated static func scene(_ place: Place, water: WaterGrid, heights: HeightGrid, east: Double = 0,
                                          north: Double = 0, played: GameWorld? = nil) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let landmark = place.landmark, degree = 111_319.49
        let world = try played ?? Self.world(latitude: landmark.latitude + north / degree, longitude: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180)), water: water)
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
        // Without its track a builder draws a landmark whatever runs through it.
        builder.populateTrackLinesForClearance(snapshot)
        return (builder, frame)
    }

    /// `model`'s triangles as it is laid, metres east, north and up.
    private nonisolated static func placed(_ model: LandmarkMesh, east: Float, north: Float, foot: Float) -> [[SIMD3<Float>]] {
        stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { SIMD3($0.x + east, $0.y + north, $0.z + foot) }
        }
    }

    /// Triangles found by the 8 m squares of the plan they are over, and
    /// whether another goes through one of them.
    private struct Pieces: Sendable {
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

    private nonisolated static func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }

    private nonisolated static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
