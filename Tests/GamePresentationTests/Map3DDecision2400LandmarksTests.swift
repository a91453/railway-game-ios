import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2400: Kongobuji on Koyasan and Ishiyamadera in Otsu, the two
/// temples on their hillsides, from the studio's models: where they were
/// surveyed, on ground fitted to a survey, at one height over the sea from
/// each of Kansai's beginnings; the ground over none of their courts and no
/// hole beside them; Ishiyamadera's main hall out over its valley on its
/// posts; of the real buildings only their own not drawn again, no street, no
/// tree and no lamp of the map's in them; no line on sale within 900 m; their
/// light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2400LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let kongobuji = Checks.Site(landmark: Map3DKongobuji.registration, origin: (34.213938048675935, 135.58367172616136), shift: (0, 0),
                                               faces: (5_998, 2_638), box: [-111.71, 111.71, -73.93, 73.93], foot: 815, covered: 0, bare: 0, own: 12, neighbours: 20)
    private static let ishiyamadera = Checks.Site(landmark: Map3DIshiyamadera.registration, origin: (34.960667726250, 135.905875392419), shift: (0, 0),
                                                  faces: (6_000, 2_616), box: [-45.03, 45.03, -47.06, 47.06], foot: 90.4, covered: 0, bare: 0, own: 6, neighbours: 5)
    private static let sites = [kongobuji, ishiyamadera]

    // MARK: - Read-only shared fixtures (decision 2469)

    private struct ValueBox<Value>: @unchecked Sendable { let value: Value }

    private enum Temple: Int, CaseIterable, Sendable {
        case kongobuji, ishiyamadera

        var landmark: Map3DLandmarkRegistration {
            switch self {
            case .kongobuji: Map3DKongobuji.registration
            case .ishiyamadera: Map3DIshiyamadera.registration
            }
        }

        var surveyed: Map3DSurveyedGround {
            switch self {
            case .kongobuji: Map3DKongobuji.ground
            case .ishiyamadera: Map3DIshiyamadera.ground
            }
        }

        var box: [Float] {
            switch self {
            case .kongobuji: [-111.71, 111.71, -73.93, 73.93]
            case .ishiyamadera: [-45.03, 45.03, -47.06, 47.06]
            }
        }

        var foot: Float {
            switch self {
            case .kongobuji: 815
            case .ishiyamadera: 90.4
            }
        }
    }

    private final class Pending<Value: Sendable>: @unchecked Sendable {
        private let state = NSCondition()
        private var value: Value?, failure: (any Error)?, ended = false, unwanted = false

        var isFinished: Bool { state.withLock { ended } }

        init(_ work: @escaping @Sendable (_ isCancelled: @escaping @Sendable () -> Bool) throws -> Value) {
            let thread = Thread { [self] in
                do {
                    let made = try work { [self] in state.withLock { unwanted } }
                    state.withLock { value = made; ended = true; state.broadcast() }
                } catch {
                    state.withLock { failure = error; ended = true; state.broadcast() }
                }
            }
            thread.stackSize = 16 << 20
            thread.start()
        }

        func take() throws -> Value {
            try state.withLock {
                while !ended { state.wait() }
                if let failure { throw failure }
                defer { value = nil }
                return value!
            }
        }

        func cancel() { state.withLock { unwanted = true } }

        func waitAndClear() {
            state.withLock {
                unwanted = true
                while !ended { state.wait() }
                value = nil
                failure = nil
            }
        }
    }

    private final class ParallelState<Value: Sendable>: @unchecked Sendable {
        let lock = NSLock()
        var next = 0, results: [Value?], failure: (any Error)?
        init(_ count: Int) { results = Array(repeating: nil, count: count) }
    }

    private nonisolated static func parallel<Value: Sendable>(
        _ count: Int,
        limit: Int = 4,
        _ work: @escaping @Sendable (Int) throws -> Value
    ) throws -> [Value] {
        guard count > 0 else { return [] }
        let state = ParallelState<Value>(count), group = DispatchGroup()
        for _ in 0..<min(count, limit) {
            group.enter()
            let thread = Thread {
                defer { group.leave() }
                while true {
                    let index: Int? = state.lock.withLock {
                        guard state.failure == nil, state.next < count else { return nil }
                        defer { state.next += 1 }
                        return state.next
                    }
                    guard let index else { return }
                    do {
                        let made = try work(index)
                        state.lock.withLock { state.results[index] = made }
                    } catch {
                        state.lock.withLock { if state.failure == nil { state.failure = error } }
                        return
                    }
                }
            }
            thread.stackSize = 16 << 20
            thread.start()
        }
        group.wait()
        if let failure = state.failure { throw failure }
        return state.results.map { $0! }
    }

    /// Read-only Kansai start-0 world, per-temple levelled builders, base map,
    /// landmark meshes and solids, plus cancellable parallel 3D prop scenes.
    private final class Cache {
        let ground: OverseasGround
        let start0World: GameWorld
        let start0Frame: RealWorldFrame
        let builders: [Temple: Map3DScene.Builder]
        let baseMap: BaseMapTiles
        let models: [Temple: (near: LandmarkMesh, far: LandmarkMesh)]
        let solids: [Temple: (near: Solid, far: Solid)]
        let propScenes: [Temple: Pending<Map3DScene>]

        init(ground: OverseasGround) throws {
            self.ground = ground
            let maps = ground.baseMaps
            let baseMap = try BaseMapTiles(data: try XCTUnwrap(maps.first), cities: Array(maps.dropFirst()))
            self.baseMap = baseMap
            var mapped = GameWorld.newOverseasGame(ground, start: 0)
            try mapped.mapGround()
            let world = mapped
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            start0World = world
            start0Frame = frame

            let built = try Map3DDecision2400LandmarksTests.parallel(Temple.allCases.count, limit: 2) { index -> ValueBox<Map3DScene.Builder> in
                let temple = Temple.allCases[index]
                return ValueBox(value: Map3DDecision2400LandmarksTests.makeBuilder(temple.landmark, ground: ground, world: world, frame: frame))
            }
            var builders: [Temple: Map3DScene.Builder] = [:]
            var models: [Temple: (near: LandmarkMesh, far: LandmarkMesh)] = [:]
            var solids: [Temple: (near: Solid, far: Solid)] = [:]
            var propScenes: [Temple: Pending<Map3DScene>] = [:]
            for (temple, box) in zip(Temple.allCases, built) {
                let builder = box.value
                builders[temple] = builder
                let near = temple.landmark.model(full: true), far = temple.landmark.model(full: false)
                models[temple] = (near, far)
                solids[temple] = (Solid(near), Solid(far))
                let region = builder.region, originX = builder.originX, originY = builder.originY
                let heights = ground.heights, water = ground.water
                propScenes[temple] = Pending { isCancelled in
                    try Map3DScene(world: world, snapshot: nil, skyline: nil, frame: (region, originX, originY),
                                   baseMap: baseMap, cityTiles: [], heights: heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: water,
                                   isCancelled: isCancelled)
                }
            }
            self.builders = builders
            self.models = models
            self.solids = solids
            self.propScenes = propScenes
        }

        var activePropWorkers: Int { propScenes.values.filter { !$0.isFinished }.count }

        func builderCopy(for temple: Temple) -> Map3DScene.Builder {
            var copy = builders[temple]!
            copy.shared = Map3DSharedBuild()
            return copy
        }

        func cancelAndWait() {
            for pending in propScenes.values { pending.cancel() }
            for pending in propScenes.values { pending.waitAndClear() }
        }
    }

    private static var cache: Cache?

    private static func shared() throws -> Cache {
        if let cache { return cache }
        let made = try Cache(ground: try kansai())
        cache = made
        return made
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            cache?.cancelAndWait()
            cache = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it.
    func testTheyStandAsSurveyed() throws { try Checks.checkModels(Self.sites) }

    /// Every corner listed is one of the ground's, at its height, and the
    /// ground is the same from each of the map's six beginnings.
    func testOneGroundWhereverTheGameBegan() throws {
        let cache = try Self.shared()
        let ground = cache.ground
        XCTAssertEqual(ground.layout.starts.count, 6)

        struct StartSample: Sendable {
            let start: Int
            let perTemple: [(expected: Int, corners: [(actual: Float, expected: Float)], grid: [Float])]
        }

        let start0 = StartSample(start: 0, perTemple: Temple.allCases.map { temple in
            Self.sampleGround(temple: temple, builder: cache.builders[temple]!, frame: cache.start0Frame)
        })
        let restStarts = Array(1..<ground.layout.starts.count)
        let workerBudget = max(1, 4 - cache.activePropWorkers)
        let rest = try Self.parallel(restStarts.count, limit: workerBudget) { offset -> StartSample in
            let start = restStarts[offset]
            var world = GameWorld.newOverseasGame(ground, start: start)
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let perTemple = Temple.allCases.map { temple in
                let builder = Self.makeBuilder(temple.landmark, ground: ground, world: world, frame: frame)
                return Self.sampleGround(temple: temple, builder: builder, frame: frame)
            }
            return StartSample(start: start, perTemple: perTemple)
        }
        let allStarts = [start0] + rest
        for (templeIndex, site) in Self.sites.enumerated() {
            var seen = Set<[Float]>()
            for sample in allStarts {
                let entry = sample.perTemple[templeIndex]
                XCTAssertEqual(entry.corners.count, entry.expected, site.landmark.id)
                for corner in entry.corners {
                    XCTAssertEqual(corner.actual, corner.expected, accuracy: 0.001, "\(site.landmark.id) from \(sample.start)")
                }
                seen.insert(entry.grid)
            }
            XCTAssertEqual(seen.count, 1, site.landmark.id)
            print("DECISION-2400 \(site.landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every beginning")
        }
    }

    func testKongobujiOnTheMap() throws {
        _ = try Self.shared()
        try Checks.checkMap(Self.kongobuji)
    }

    func testIshiyamaderaOnTheMap() throws {
        _ = try Self.shared()
        try Checks.checkMap(Self.ishiyamadera)
    }

    /// The ground as the map lays it: none over a floor or a court, no hole
    /// beside them, nothing cut away with nothing over it.
    func testTheLaidGround() throws {
        let cache = try Self.shared()
        struct LaidPass: Sendable {
            let full: Bool, spots: Int, over: Float, worst: (Float, Float), toes: Int, bare: Int, holes: [(Float, Float)]
        }
        struct LaidReport: Sendable {
            let id: String, stands: Bool?, foot: Float, expectedFoot: Float, added: Bool, passes: [LaidPass]
        }
        let inputs = Temple.allCases.map { temple -> (temple: Temple, builder: ValueBox<Map3DScene.Builder>, frame: RealWorldFrame, solids: ValueBox<(near: Solid, far: Solid)>) in
            (temple, ValueBox(value: cache.builderCopy(for: temple)), cache.start0Frame, ValueBox(value: cache.solids[temple]!))
        }
        let workerBudget = max(1, min(inputs.count, 4 - cache.activePropWorkers))
        let reports = try Self.parallel(inputs.count, limit: workerBudget) { index -> LaidReport in
            let item = inputs[index]
            let temple = item.temple, landmark = temple.landmark, box = temple.box
            var builder = item.builder.value
            let stands = builder.state.terraces.stands[landmark.id]
            let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            let added = builder.addHongKongLandmarks(frame: item.frame).contains(landmark.id)
            builder.nearMeshes = [:]
            builder.target = .near
            builder.addGround(water: false)
            let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
            let passes: [LaidPass] = [(true, item.solids.value.near), (false, item.solids.value.far)].map { full, body in
                func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
                func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                    [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                        top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                    }
                }
                var spots = 0, over = -Float.infinity, bare = 0, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0
                for x in stride(from: box[0] - 1.77, to: box[1] + 2, by: 1.5) {
                    for y in stride(from: box[2] - 1.77, to: box[3] + 2, by: 1.5) {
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
                return LaidPass(full: full, spots: spots, over: over, worst: worst, toes: toes, bare: bare, holes: holes)
            }
            return LaidReport(id: landmark.id, stands: stands, foot: foot, expectedFoot: temple.foot, added: added, passes: passes)
        }
        for report in reports {
            XCTAssertEqual(report.stands, true)
            XCTAssertEqual(report.foot, report.expectedFoot, accuracy: 0.01, "\(report.id)")
            XCTAssertTrue(report.added, "\(report.id)")
            for pass in report.passes {
                print("DECISION-2400 \(report.id) \(pass.full ? "near" : "far"): \(pass.spots) spots, the laid ground \(pass.over) m over their floors at \(pass.worst), over \(pass.toes) spots of their banks' toes; \(pass.bare) bare, \(pass.holes.count) holes \(pass.holes.prefix(6))")
                XCTAssertGreaterThan(pass.spots, 2_000, report.id)
                XCTAssertLessThan(pass.over, 0, "\(report.id): the laid ground at \(pass.worst)")
                XCTAssertEqual(pass.bare, 0, "\(report.id): cut with nothing over it")
                XCTAssertEqual(pass.holes.count, 0, "\(report.id): no ground")
            }
        }
    }

    /// Ishiyamadera's main hall stands out over its valley (懸造): the posts
    /// under its floor's front come down into the ground, every one of them,
    /// and the tallest shows metres of itself.
    func testTheMainHallStandsOnItsPosts() throws {
        let cache = try Self.shared()
        let landmark = Self.ishiyamadera.landmark, builder = cache.builders[.ishiyamadera]!, models = cache.models[.ishiyamadera]!
        let foot = landmark.baseHeight - landmark.sink, head: Float = 18.63, toe: Float = 12
        for (full, model) in [(true, models.near), (false, models.far)] {
            // Each corner of a post's head: how far down to the ground there,
            // the map's or, where it is cut away, the model's own.
            let shown = model.vertices.filter { $0.color == Map3DPalette.trunk && abs($0.z - head) < 0.02 }.map { corner in
                var ground = builder.steadyGround(x: corner.x, z: -corner.y) - foot
                if let cut = landmark.terraces.first(where: { $0.holds(x: corner.x, y: corner.y) }) { ground = min(ground, cut.floor(x: corner.x, y: corner.y)) }
                return head - ground
            }
            print("DECISION-2400 posts \(full ? "near" : "far"): \(shown.count) corners of their heads, \(shown.min() ?? 0) to \(shown.max() ?? 0) m over the ground")
            XCTAssertGreaterThanOrEqual(shown.count, full ? 80 : 40)
            XCTAssertLessThan(try XCTUnwrap(shown.max()), head - toe, "a post that ends in the air")
            XCTAssertGreaterThan(try XCTUnwrap(shown.max()), 3, "its posts are buried")
        }
    }

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses either is free from half a metre over the ground to
    /// five metres, so the castle's north gate keeps its five metres.
    func testTheStreets() throws {
        let cache = try Self.shared()
        for temple in Temple.allCases {
            let landmark = temple.landmark, builder = cache.builders[temple]!, frame = cache.start0Frame
            let foot = landmark.baseHeight - landmark.sink, body = cache.solids[temple]!.near
            let map = Map3DBaseMap(tiles: cache.baseMap, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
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
            print("DECISION-2400 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// None of the lines on sale comes within 900 m of either, so that no
    /// purchase touches the ground they stand on.
    func testNoLineOnSaleComesNearThem() throws {
        let cache = try Self.shared()
        let railways = try KansaiRailwaysTests.railways()
        let frame = cache.start0Frame
        for site in Self.sites {
            let at = frame.worldPosition(latitude: site.landmark.latitude, longitude: site.landmark.longitude)
            let nearest = railways.lines.flatMap(\.points).map { point in
                let to = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return hypot(Double(to.x - at.x), Double(to.y - at.y)) / Double(WorldCoordinate.unitsPerMetre)
            }.min() ?? 0
            print("DECISION-2400 \(site.landmark.id): the nearest line \(nearest) m away")
            XCTAssertGreaterThan(nearest, 900, site.landmark.id)
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        let cache = try Self.shared()
        let frame = cache.start0Frame
        for temple in Temple.allCases {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = cache.builderCopy(for: temple)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(temple.landmark.id), stands, "\(temple.landmark.id) \(kind)")
            }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in either; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let cache = try Self.shared()
        for temple in Temple.allCases {
            let landmark = temple.landmark
            let scene = try cache.propScenes[temple]!.take()
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = cache.solids[temple]!.near, standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2400 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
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
                print("DECISION-2400 \(name): floodlit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.2, name)
            }
        }
    }

    // MARK: -

    private static func kansai() throws -> OverseasGround { try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get() }

    private nonisolated static func makeBuilder(_ landmark: Map3DLandmarkRegistration, ground: OverseasGround,
                                                world: GameWorld, frame: RealWorldFrame) -> Map3DScene.Builder {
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
        return builder
    }

    private nonisolated static func sampleGround(temple: Temple, builder: Map3DScene.Builder, frame: RealWorldFrame)
        -> (expected: Int, corners: [(actual: Float, expected: Float)], grid: [Float]) {
        var builder = builder
        let surveyed = temple.surveyed, box = temple.box
        let corners = builder.surveyedCorners(of: surveyed, frame: frame).map {
            (builder.groundCorner(row: $0.row, column: $0.column), $0.height)
        }
        let grid = stride(from: box[0] - 30, through: box[1] + 30, by: 4).flatMap { x in
            stride(from: box[2] - 30, through: box[3] + 30, by: 4).map { builder.steadyGround(x: x, z: -$0) }
        }
        return (surveyed.corners.count, corners, grid)
    }

    private nonisolated static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
