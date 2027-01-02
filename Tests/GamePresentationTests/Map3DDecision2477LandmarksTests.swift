import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2477: Taichung's National Library of Public Information, the
/// Imperial Sugar Company's office, the Green Museumbrary and the shopping
/// centre beside the Intercontinental Baseball Stadium, from the author's
/// models: where they were surveyed; wherever the game began no footing in
/// the air, no floor and no pane under the ground; clear of the streets; of
/// the real buildings only their own not drawn again, the ballpark and its
/// domed hall still there; no tree or lamp of the map's in them; no real line
/// near; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2477LandmarksTests: XCTestCase {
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

    private nonisolated static let library = Place(landmark: Map3DTaichungPublicLibrary.registration, latitude: 24.127221124699016, longitude: 120.6705836121702,
                                                   near: 8_196, far: 3_590, own: 1, buried: 0.5)
    private nonisolated static let office = Place(landmark: Map3DTaichungSugarFactory.registration, latitude: 24.137727280734726, longitude: 120.69215219556091,
                                                  near: 5_492, far: 2_398, own: 3, buried: 1)
    private nonisolated static let museumbrary = Place(landmark: Map3DTaichungGreenMuseumbrary.registration, latitude: 24.192898961956846, longitude: 120.65458141870567,
                                                       near: 8_496, far: 3_600, own: 7, buried: 0.5)
    private nonisolated static let mall = Place(landmark: Map3DTaichungIntercontinentalMall.registration, latitude: 24.199333656072525, longitude: 120.68589238591834,
                                                near: 5_998, far: 2_596, own: 1, buried: 0.5)
    private nonisolated static let places = [library, office, museumbrary, mall]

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
                return Box(value: (builder, frame, Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)))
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
                    XCTAssertEqual(high - low, size, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual((high + low) / 2, 0, accuracy: 0.02, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Whichever of the ground's 64 m squares the game began on: every
    /// footing goes down into the drawn ground, and no pane has the ground
    /// over its sill (but for the shopping centre's eastern shop windows,
    /// down the slope of its street).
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
            print("DECISION-2477 \(place.id): \(feet.count) footings in 64 beginnings, its foot at \(starts.map(\.foot).min()!) to \(starts.map(\.foot).max()!) m, \(least.buried) m or more in the ground (at \(least.bare)); its lowest pane \(sill.sill) m over it (at \(sill.low))")
            XCTAssertGreaterThan(feet.count, 300, place.id)
            XCTAssertGreaterThan(least.buried, place.buried, "\(place.id): a footing in the air at \(least.bare)")
            if place.id != Self.mall.id { XCTAssertGreaterThan(sill.sill, 0, "\(place.id): a pane under the ground at \(sill.low)") }
        }
    }

    /// The ground as the map lays it, its lawns, parks and ponds too, from
    /// several beginnings: over no floor of theirs but the lowest steps of
    /// the library's flights, no hole beside them.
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
                print("DECISION-2477 \(id) from \(begun[index % begun.count]) \(name): \(level.covered) of \(level.spots) spots covered, the laid ground \(level.over) m over their floors at \(level.worst); \(level.holes.count) holes \(level.holes.prefix(4))")
                XCTAssertGreaterThan(level.spots, 2_000, id)
                let steps = id == Self.library.id
                XCTAssertLessThan(level.over, steps ? 0.4 : 0, "\(id) \(name): the laid ground at \(level.worst)")
                XCTAssertLessThan(level.covered, steps ? level.spots / 300 : 1, "\(id) \(name): the laid ground at \(level.worst)")
                XCTAssertEqual(level.holes.count, 0, "\(id) \(name): no ground")
            }
        }
    }

    /// Of the real buildings only their own are not drawn again, every one
    /// each was told to leave stands, and none of those drawn has a corner in
    /// it.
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
                // Nor is one that is another landmark's: the ballpark's.
                if Self.triangles(alone) > placed { stays.append(ring) } else if abs(middle.x) < landmark.size.x / 2, abs(middle.z) < landmark.size.y / 2 { gone.append("(\(middle.x), \(-middle.z))") }
            }
            let within = stays.filter { $0.contains { !body.crossings($0.x, -$0.z).isEmpty } }
            let lost = landmark.keeps.filter { spot in !stays.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) } }
            print("DECISION-2477 \(place.id): not drawn \(gone.count) \(gone); \(stays.count) drawn within \(reach) m, \(within.count) with a corner in it; keeps not there \(lost)")
            XCTAssertEqual(gone.count, place.own, place.id)
            // The one building that stood by the shopping centre, the domed
            // hall, is a landmark of its own since decision 2604.
            if place.id == Self.mall.id { XCTAssertTrue(stays.isEmpty, place.id) } else { XCTAssertGreaterThan(stays.count, landmark.keeps.count, place.id) }
            XCTAssertEqual(within.count, 0, "\(place.id): a neighbour in it")
            XCTAssertTrue(lost.isEmpty, "\(place.id): \(lost)")
        }
    }

    /// The Intercontinental Baseball Stadium west of the shopping centre
    /// stands too, 5 m or more between the two.
    func testTheBallparkStandsBesideTheShoppingCentre() throws {
        let cache = try Self.cache(), stadium = Map3DIntercontinentalBaseball.registration
        var (builder, frame) = cache.scenes[3]
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).isSuperset(of: [Self.mall.id, stadium.id]))
        let at = frame.worldPosition(latitude: stadium.latitude, longitude: stadium.longitude), middle = builder.point(x: at.x, y: at.y, height: 0)
        for (full, body) in zip([true, false], cache.bodies[3]) {
            // The rest of it is farther off than the 12 m looked round each.
            let side = Self.mall.landmark.size.x / 2 + 12
            let ballpark = Set(stadium.model(full: full).vertices.map { SIMD2($0.x + middle.x, $0.y - middle.z) }.filter { $0.x > -side })
            XCTAssertGreaterThan(ballpark.count, 100)
            let nearest = ballpark.map { corner in
                stride(from: Float(0), to: 12, by: 0.5).first { reach in
                    (0..<24).contains { turn in
                        let way = Float(turn) * .pi / 12
                        return !body.crossings(corner.x + reach * cos(way), corner.y + reach * sin(way)).isEmpty
                    }
                } ?? 12
            }.min()
            print("DECISION-2477 the ballpark \(full ? "near" : "far"): \(nearest ?? -1) m from the shopping centre")
            XCTAssertGreaterThan(try XCTUnwrap(nearest), 5)
        }
    }

    /// No street for cars, as wide as the map draws it, comes into any.
    func testTheStreetsAreClear() throws {
        let cache = try Self.cache()
        for (index, place) in Self.places.enumerated() {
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
                            if cache.bodies[index].contains(where: { !$0.crossings(p.x, -p.z).isEmpty }) { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            print("DECISION-2477 \(place.id): \(near) stretches of street round it, touching \(touching.sorted())")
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
            print("DECISION-2477 \(place.id): \(props[index].count) props round it, \(standing.count) in it \(standing.prefix(5))")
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
            print("DECISION-2477 \(place.id): the nearest real line \(nearest)")
            XCTAssertGreaterThan(nearest.metres, hypot(place.landmark.size.x, place.landmark.size.y) / 2 + 130, place.id)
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
                print("DECISION-2477 \(name): floodlit \(lit), glass \(glass) of it")
                XCTAssertGreaterThan(lit, 0, name)
                XCTAssertGreaterThan(glass, 0, name)
                XCTAssertLessThan(lit, 0.3, name)
            }
        }
    }

    // MARK: -

    private nonisolated static func foot(_ place: Place, _ builder: Map3DScene.Builder) -> Float {
        max(builder.steadyGround(x: 0, z: 0), place.landmark.baseHeight) - place.landmark.sink
    }

    /// The scene round one of a game begun so far east and north of it, its
    /// middle at the scene's, the ground as the map draws it.
    private nonisolated static func scene(_ place: Place, water: WaterGrid, heights: HeightGrid, east: Double = 0,
                                          north: Double = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let landmark = place.landmark, degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        var world = GameWorld.newGame(anchor: anchor, land: [], water: water.cells(frame: start, bounds: GameWorld.newGameBounds))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: heights)
        builder.state.water.grid = water
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return (builder, frame)
    }

    private nonisolated static func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }

    private nonisolated static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
