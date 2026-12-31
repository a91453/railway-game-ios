import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2517: Taichung's convention center, transit hub and skybridge at
/// Shuinan and the old distillery, from the author's models: where they were
/// surveyed; wherever the game began no footing in the air, no floor and no
/// pane under the ground; the three of Shuinan meeting without a step or a
/// gap, on a city's map and on the whole of Taiwan's, none coming through
/// another; the streets under the bridge with 5.5 m or more clear; of the real
/// buildings only their own not drawn again; nothing of the map's coming
/// through them; the railway bought, the distillery still there; their light
/// after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2517LandmarksTests: XCTestCase {
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private struct Place: Sendable {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, the middle of its plan.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// How many of the map's buildings are its own.
        let own: Int
        /// How deep its shallowest footing is in the drawn ground at least.
        let buried: Float
        var id: String { landmark.id }
    }

    private nonisolated static let center = Place(landmark: Map3DTaichungConventionCenter.registration, latitude: 24.19383772796609, longitude: 120.65178870729916,
                                                  near: 9_994, far: 4_392, own: 1, buried: 1.5)
    private nonisolated static let hub = Place(landmark: Map3DShuinanTransitHub.registration, latitude: 24.19736612465192, longitude: 120.65315366206795,
                                               near: 9_988, far: 4_388, own: 2, buried: 0.5)
    private nonisolated static let bridge = Place(landmark: Map3DShuinanSkybridge.registration, latitude: 24.195949915162444, longitude: 120.653435,
                                                  near: 8_000, far: 3_514, own: 8, buried: 0.5)
    private nonisolated static let distillery = Place(landmark: Map3DTaichungDistillery.registration, latitude: 24.13218263, longitude: 120.68149565843422,
                                                      near: 10_000, far: 4_396, own: 28, buried: 2)
    private nonisolated static let places = [center, hub, bridge, distillery]
    /// The three of Shuinan, laid from the bridge.
    private nonisolated static let shuinan = [center, hub, bridge]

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
        let maps: [Map3DBaseMap]

        init() throws {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("RailwayGameApp/Resources")
            func file(_ path: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(path), options: .alwaysMapped) }
            let water = try WaterGrid(data: file("RealWorld/taiwan_water.json")), heights = try HeightGrid(data: file("RealWorld/taiwan_heights.dat"))
            let tiles = try BaseMapTiles(data: file("BaseMap/taiwan.pmtiles"), cities: [])
            (self.water, self.heights, baseMap) = (water, heights, tiles)
            footprints = try FootprintTiles(data: file("BaseMap/taiwan_buildings.pmtiles"), cities: [])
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
    /// studio's origin, the middle of its plan.
    func testTheyStandAsSurveyed() throws {
        for place in Self.places {
            let landmark = place.landmark, id = place.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            XCTAssertEqual(landmark.latitude, place.latitude, accuracy: 1e-9, id)
            XCTAssertEqual(landmark.longitude, place.longitude, accuracy: 1e-9, id)
            for (full, faces) in [(true, place.near), (false, place.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    let low = try XCTUnwrap(values.min()), high = try XCTUnwrap(values.max())
                    // The center's far roof reaches 0.32 m further west.
                    XCTAssertEqual(high - low, size, accuracy: full ? 0.02 : 0.35, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: full ? 0.05 : 0.2, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on: every
    /// footing goes down into the drawn ground, and no pane has the ground
    /// over its sill (but for the bridge's three lifts, whose glass goes down
    /// into the park).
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
            let spots = feet, sills = Array(panes)
            let starts = try Self.parallel(64) { step -> (foot: Float, buried: Float, bare: SIMD3<Float>, sill: Float, low: SIMD3<Float>) in
                let (builder, _) = try Self.scene(place, water: water, heights: heights, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
                let foot = Self.foot(place, builder)
                func over(_ spot: SIMD3<Float>) -> Float { builder.steadyGround(x: spot.x, z: -spot.y) - foot - spot.z }
                var (buried, bare, sill, low) = (Float.infinity, SIMD3<Float>.zero, Float.infinity, SIMD3<Float>.zero)
                for spot in spots where over(spot) < buried { (buried, bare) = (over(spot), spot) }
                for spot in sills where -over(spot) < sill { (sill, low) = (-over(spot), spot) }
                return (foot, buried, bare, sill, low)
            }
            let least = try XCTUnwrap(starts.min { $0.buried < $1.buried }), sill = try XCTUnwrap(starts.min { $0.sill < $1.sill })
            print("DECISION-2517 \(place.id): \(feet.count) footings in 64 beginnings, its foot at \(starts.map(\.foot).min()!) to \(starts.map(\.foot).max()!) m, \(least.buried) m or more in the ground (at \(least.bare)); its lowest pane \(sill.sill) m over it (at \(sill.low))")
            XCTAssertGreaterThan(feet.count, place.id == Self.bridge.id ? 40 : 300, place.id)
            if place.id != Self.distillery.id { for start in starts { XCTAssertEqual(start.foot, Self.fixedFoot(place), accuracy: 0.001, place.id) } }
            XCTAssertGreaterThan(least.buried, place.buried, "\(place.id): a footing in the air at \(least.bare)")
            if place.id != Self.bridge.id { XCTAssertGreaterThan(sill.sill, 0, "\(place.id): a pane under the ground at \(sill.low)") }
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
                print("DECISION-2517 \(id) from \(begun[index % begun.count]) \(name): \(level.covered) of \(level.spots) spots covered, the laid ground \(level.over) m over their floors at \(level.worst); \(level.holes.count) holes \(level.holes.prefix(4))")
                XCTAssertGreaterThan(level.spots, 2_000, id)
                // At most the sloping side of one edge of the hub's paving.
                XCTAssertLessThan(level.over, 0.2, "\(id) \(name): the laid ground at \(level.worst)")
                XCTAssertLessThan(level.covered, 4, "\(id) \(name): the laid ground at \(level.worst)")
                XCTAssertEqual(level.holes.count, 0, "\(id) \(name): no ground")
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, every one
    /// each was told to leave stands, and none of those drawn has a corner in
    /// it; and the four old boxes round the bridge are gone.
    func testTheirNeighboursAreDrawn() throws {
        let cache = try Self.cache()
        for (index, place) in Self.places.enumerated() {
            let landmark = place.landmark, reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40, body = cache.bodies[index][0]
            var (builder, frame) = cache.scenes[index]
            var bare = builder
            bare.target = .near
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(place.id))
            builder.target = .near
            let placed = Self.triangles(builder), empty = Self.triangles(bare)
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
                // Nor is one whose middle is beyond it: a neighbouring landmark's.
                if Self.triangles(alone) > placed { stays.append(ring) } else if abs(middle.x) < landmark.size.x / 2, abs(middle.z) < landmark.size.y / 2 { gone.append("(\(middle.x), \(-middle.z))") }
            }
            let within = stays.filter { $0.contains { !body.crossings($0.x, -$0.z).isEmpty } }
            let lost = landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) } }
            print("DECISION-2517 \(place.id): not drawn \(gone.count) \(gone); \(stays.count) drawn within \(reach) m, \(within.count) with a corner in it; keeps not there \(lost)")
            XCTAssertEqual(gone.count, place.own, place.id)
            XCTAssertGreaterThan(stays.count, landmark.keeps.count, place.id)
            XCTAssertEqual(within.count, 0, "\(place.id): a neighbour in it")
            XCTAssertTrue(lost.isEmpty, "\(place.id): \(lost)")
        }
    }

    /// The three of Shuinan on a city's map and on the whole of Taiwan's, where
    /// a metre is drawn 0.46 % longer: as far apart as they really are, the
    /// bridge's deck running on into the hub's and onto the center's terrace
    /// with no gap over a centimetre or two and no step, near and far.
    func testTheThreeOfShuinanMeet() throws {
        let cache = try Self.cache()
        var whole = GameWorld.newWholeTaiwanGame()
        try whole.mapGround()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        for (name, frame) in [("the city", cache.scenes[2].frame), ("the whole of Taiwan", try XCTUnwrap(RealWorldFrame(world: whole)))] {
            let laid = Self.shuinan.map { frame.worldPosition(ofLandmark: $0.id, latitude: $0.latitude, longitude: $0.longitude) }
            for (place, at) in zip(Self.shuinan, laid) {
                let east = (at.x - laid[2].x) / metre, north = (laid[2].y - at.y) / metre
                XCTAssertEqual(east, (place.longitude - Self.bridge.longitude) * 111_319.49 * cos(Self.bridge.latitude * .pi / 180), accuracy: 0.01, "\(place.id) on \(name)")
                XCTAssertEqual(north, (place.latitude - Self.bridge.latitude) * 111_319.49, accuracy: 0.01, "\(place.id) on \(name)")
            }
            // Where each end's middle is, the way on from it, and its height.
            let ends = [(other: 1, latitude: 24.197093357508454, longitude: 120.65366214009956, on: 334.06, half: Float(4.5), deck: Map3DShuinanSkybridge.northEnd),
                        (other: 0, latitude: 24.194820183728527, longitude: 120.65325774438001, on: 248.29091, half: 3.5, deck: 119.12)]
            for (full, level) in [(true, 0), (false, 1)] {
                for end in ends {
                    var two: [(body: Solid, east: Float, north: Float, foot: Float)] = []
                    for index in [2, end.other] {
                        let east = Float((laid[index].x - laid[2].x) / metre), north = Float((laid[2].y - laid[index].y) / metre)
                        two.append((cache.bodies[index][level], east, north, Self.fixedFoot(Self.shuinan[index])))
                    }
                    let shrink = 111_319.49 * cos(Self.bridge.latitude * .pi / 180)
                    let x = Float((end.longitude - Self.bridge.longitude) * shrink), y = Float((end.latitude - Self.bridge.latitude) * 111_319.49)
                    let turn = Float(end.on * .pi / 180), way = SIMD2<Float>(sin(turn), cos(turn)), side = SIMD2<Float>(cos(turn), -sin(turn)), middle = SIMD2<Float>(x, y)
                    var gap = 0, step: Float = 0, floors = 0
                    for across in stride(from: -end.half, through: end.half, by: 0.47) {
                        var open = 0
                        for along in stride(from: Float(-0.3), through: 0.3, by: 0.005) {
                            let p: SIMD2<Float> = middle + way * along + side * across
                            var off = Float.infinity
                            for one in two {
                                for floor in one.body.crossings(p.x - one.east, p.y - one.north) where floor.up { off = min(off, abs(floor.height + one.foot - end.deck)) }
                            }
                            // A ledge under the seam is no floor to walk on.
                            if off < 0.03 {
                                open = 0
                                floors += 1
                                step = max(step, off)
                            } else {
                                open += 1
                            }
                            gap = max(gap, open)
                        }
                    }
                    print("DECISION-2517 on \(name), \(full ? "near" : "far"), onto \(Self.shuinan[end.other].id): \(floors) spots of floor at \(end.deck) m, \(step) m off it at most within 30 cm; the widest gap \(Float(gap) * 0.5) cm")
                    XCTAssertGreaterThan(floors, 1_500)
                    XCTAssertLessThanOrEqual(gap, 4)
                }
            }
        }
    }

    /// None of the three comes through another: no side of a triangle of one
    /// goes more than a centimetre through one of another's, near or far.
    func testTheThreeOfShuinanKeepClearOfOneAnother() throws {
        let (_, frame) = try Self.cache().scenes[2], metre = Double(WorldCoordinate.unitsPerMetre)
        let laid = Self.shuinan.map { frame.worldPosition(ofLandmark: $0.id, latitude: $0.latitude, longitude: $0.longitude) }
        for full in [true, false] {
            let pieces = Self.shuinan.indices.map { index -> Pieces in
                let east = Float((laid[index].x - laid[2].x) / metre), north = Float((laid[2].y - laid[index].y) / metre)
                return Pieces(Self.placed(Self.shuinan[index].landmark.model(full: full), east: east, north: north, foot: Self.fixedFoot(Self.shuinan[index])))
            }
            for (a, b) in [(0, 1), (0, 2), (1, 2)] {
                let hits = pieces[a].triangles.compactMap { pieces[b].pierced(by: $0) }
                print("DECISION-2517 \(full ? "near" : "far") \(Self.shuinan[a].id) and \(Self.shuinan[b].id): \(hits.count) through one another \(hits.prefix(3))")
                XCTAssertEqual(hits.count, 0, "\(Self.shuinan[a].id) \(Self.shuinan[b].id): \(hits.prefix(3))")
            }
        }
    }

    /// Of a scene as the game builds it, the real buildings and the streets
    /// with it, nothing but the ground and what lies on it comes through
    /// them: no old building, no ramp of the map's in the transit hub, whose
    /// ramps are its own.
    func testNothingOfTheMapsComesThroughThem() throws {
        let cache = try Self.cache(), (water, heights, tiles, footprints) = (cache.water, cache.heights, cache.baseMap, cache.footprints)
        let builders = Box(value: cache.scenes.map(\.builder))
        let passes = try Self.parallel(Self.places.count) { index -> (others: Int, own: Int, hits: [(spot: SIMD3<Float>, over: Float)], least: Float, under: Int) in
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
            // Under the bridge: the streets as drawn, up to its deck's girders.
            var (least, under) = (Float.infinity, 0)
            if place.id == Self.bridge.id {
                let body = Solid(landmark.model(full: true))
                let laid = Tops(others.map { $0.map { Map3DPoint($0.x, $0.z, -$0.y) } })
                for road in builder.streets(tiles) {
                    Self.eachSpot(of: road, every: 0.5) { p in
                        // Its ends are the center's and the hub's.
                        guard abs(p.y) < 118, let low = body.crossings(p.x, p.y).map(\.height).min() else { return }
                        guard let street = laid.heights(p.x, -p.y).filter({ $0 < foot + 6 }).max() else { return }
                        under += 1
                        least = min(least, low + foot - street)
                    }
                }
            }
            return (others.count, kept, hits, least, under)
        }
        for (place, pass) in zip(Self.places, passes) {
            print("DECISION-2517 \(place.id): \(pass.others) triangles of the map's round it, \(pass.own) its own, \(pass.hits.count) through it over the ground \(pass.hits.prefix(4)); \(pass.under) spots of street under it, \(pass.least) m clear at least")
            XCTAssertGreaterThan(pass.others, 500, place.id)
            XCTAssertGreaterThan(pass.own, place.near * 9 / 10, place.id)
            XCTAssertEqual(pass.hits.count, 0, "\(place.id): \(pass.hits.prefix(4))")
        }
        XCTAssertGreaterThan(passes[2].under, 100)
        XCTAssertGreaterThanOrEqual(passes[2].least, 5.5)
    }

    /// Wherever the game began the streets under the bridge have 5.5 m or
    /// more clear, over the ground as the map draws it.
    func testTheStreetsUnderTheBridgeAreClear() throws {
        let cache = try Self.cache(), (water, heights, bodies) = (cache.water, cache.heights, Box(value: cache.bodies[2])), roads = Box(value: cache.scenes[2].builder.streets(cache.baseMap))
        let passes = try Self.parallel(64) { step -> (under: Int, least: Float, at: SIMD2<Float>) in
            let (builder, _) = try Self.scene(Self.bridge, water: water, heights: heights, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
            let foot = Self.foot(Self.bridge, builder)
            var (under, least, at) = (0, Float.infinity, SIMD2<Float>.zero)
            for road in roads.value {
                Self.eachSpot(of: road, every: 1) { p in
                    for body in bodies.value {
                        guard let low = body.crossings(p.x, p.y).map(\.height).min() else { continue }
                        under += 1
                        let clear = low + foot - builder.steadyGround(x: p.x, z: -p.y)
                        if clear < least { (least, at) = (clear, p) }
                    }
                }
            }
            return (under, least, at)
        }
        let least = try XCTUnwrap(passes.min { $0.least < $1.least })
        print("DECISION-2517 the streets under the bridge, 64 beginnings: \(least.under) spots, \(least.least) m clear or more (at \(least.at))")
        XCTAssertGreaterThan(passes.map(\.under).min() ?? 0, 100)
        XCTAssertGreaterThanOrEqual(least.least, 5.5)
    }

    /// The real railway by the distillery bought and laid: it still stands,
    /// its footings in the ground.
    func testTheDistilleryStandsWithTheRailwayBought() async throws {
        let cache = try Self.cache(), place = Self.distillery, landmark = place.landmark
        var world = cache.scenes[3].builder.world
        world.setUnlimitedFunds(true)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.news.isDemo = true
        session.railways = try TRADemoTests.railways()
        session.water = cache.water
        session.heights = cache.heights
        let before = try XCTUnwrap(RealWorldFrame(world: session.world)).worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let reach = 2_500 * Double(WorldCoordinate.unitsPerMetre)
        let outcome = await session.layDemoRealLines(in: WorldRegion(minX: before.x - reach, minY: before.y - reach, maxX: before.x + reach, maxY: before.y + reach),
                                                     routes: .max, anyWidth: true, only: nil)
        XCTAssertGreaterThan(outcome?.lines ?? 0, 0, session.message?.text ?? "")
        var (builder, frame) = try Self.scene(place, water: cache.water, heights: cache.heights, played: session.world)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(place.id))
        let foot = Self.foot(place, builder)
        var least = Float.infinity
        for vertex in landmark.model(full: true).vertices where vertex.z < 0.01 { least = min(least, builder.steadyGround(x: vertex.x, z: -vertex.y) - foot) }
        print("DECISION-2517 \(place.id), \(outcome?.lines ?? 0) lines laid: its foot at \(foot) m, \(least) m or more in the ground")
        XCTAssertGreaterThan(least, place.buried)
    }
    /// No street for cars, as wide as the map draws it, comes into any but the
    /// hub's own bus ways into it (the bridge's are under it, below): nothing
    /// of theirs is less than 4.5 m over one. The distillery's lane from its
    /// west gate runs under the pipes' long roof, 6 m up.
    func testTheStreetsAreClear() throws {
        let cache = try Self.cache()
        for (index, place) in Self.places.enumerated() where place.id != Self.bridge.id {
            let builder = cache.scenes[index].builder, foot = Self.foot(place, builder)
            let reach = hypot(place.landmark.size.x, place.landmark.size.y) / 2 + 40
            var near = 0, touching = Set<String>()
            for road in cache.maps[index].groundRoads where place.id != Self.hub.id || road.kind != .service {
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
            print("DECISION-2517 \(place.id): \(near) stretches of street round it, touching \(touching.sorted())")
            XCTAssertGreaterThan(near, 1, place.id)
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
            print("DECISION-2517 \(place.id): \(props[index].count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(place.id): \(standing)")
            XCTAssertFalse(props[index].isEmpty, "\(place.id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and no
    /// real line comes near enough to any to move its ground.
    func testTheTrackKeepsClear() throws {
        let cache = try Self.cache(), railways = try TRADemoTests.railways()
        for (index, place) in Self.places.enumerated() {
            let (builder, frame) = cache.scenes[index]
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = builder
                crossed.state.track.trackLines = [(stride(from: -200, through: 200, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(place.id), stands, "\(place.id) \(kind)")
            }
            var nearest: (line: String, metres: Float) = ("", .infinity)
            for line in railways.lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) {
                    let metres = Map3DScene.Builder.distance(.zero, a, b)
                    if metres < nearest.metres { nearest = (line.lineKey, metres) }
                }
            }
            print("DECISION-2517 \(place.id): the nearest real line \(nearest)")
            XCTAssertGreaterThan(nearest.metres, hypot(place.landmark.size.x, place.landmark.size.y) / 2 + 100, place.id)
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
                print("DECISION-2517 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(lit, 0, name)
                XCTAssertGreaterThan(glass, 0, name)
                // The bridge's is its deck's edge and underside.
                XCTAssertLessThan(lit, place.id == Self.bridge.id ? 0.45 : 0.3, name)
            }
        }
    }

    // MARK: -

    private nonisolated static func foot(_ place: Place, _ builder: Map3DScene.Builder) -> Float {
        max(builder.steadyGround(x: 0, z: 0), place.landmark.baseHeight) - place.landmark.sink
    }

    /// The foot of one of Shuinan's three, the same wherever the game began:
    /// at its deck's height, or on the center's levelled ground.
    private nonisolated static func fixedFoot(_ place: Place) -> Float {
        let landmark = place.landmark
        return (landmark.baseHeight > 0 ? landmark.baseHeight : 112) - landmark.sink
    }

    /// The scene round one of a game begun so far east and north of it, its
    /// middle at the scene's, the ground as the map draws it.
    private nonisolated static func scene(_ place: Place, water: WaterGrid, heights: HeightGrid, east: Double = 0,
                                          north: Double = 0, played: GameWorld? = nil) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let landmark = place.landmark, degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        var world = played ?? GameWorld.newGame(anchor: anchor, land: [], water: water.cells(frame: start, bounds: GameWorld.newGameBounds))
        if played == nil { try world.mapGround() }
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

    /// The spots of a street over the bridge's plan, `every` so many metres
    /// along it and an eighth of its width apart, metres east and north.
    private nonisolated static func eachSpot(of road: Map3DBaseMap.Road, every: Float, _ body: (SIMD2<Float>) -> Void) {
        let half = Float(road.kind.width(ramp: road.isRamp) / 2)
        for (a, b) in zip(road.points, road.points.dropFirst()) {
            let fromX = Float(a.x), fromY = Float(-a.z), x = Float(b.x) - fromX, y = Float(-b.z) - fromY
            let length = max(0.01, hypot(x, y)), sideX = -y / length * half, sideY = x / length * half
            for along in stride(from: Float(0), through: length, by: every) {
                let share = along / length
                for across in stride(from: Float(-1), through: 1, by: 0.25) {
                    let spot = SIMD2<Float>(fromX + x * share + sideX * across, fromY + y * share + sideY * across)
                    if abs(spot.x) < 46, abs(spot.y) < 131 { body(spot) }
                }
            }
        }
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

private extension Map3DScene.Builder {
    /// The streets round the scene's middle, on bridges too.
    func streets(_ tiles: BaseMapTiles) -> [Map3DBaseMap.Road] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        return Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: originX, originY: originY).roads
    }
}
