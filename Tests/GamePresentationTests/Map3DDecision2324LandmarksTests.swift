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
/// map's in them; their light after dark; Kansai's landmarks within 90 MB.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2324LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let nijo = Checks.Site(landmark: Map3DNijoCastle.registration, origin: (35.01396608, 135.74843542), shift: (2.28, -3.23),
                                          faces: (10_000, 4_198), box: [-256.23, 256.23, -193.47, 193.47], foot: 32, covered: 0, bare: 0, own: 50, neighbours: 100)
    private static let otori = Checks.Site(landmark: Map3DOtoriTaisha.registration, origin: (34.536397369744876, 135.46047737186476), shift: (0, 0),
                                           faces: (5_992, 2_600), box: [-123, 123, -92.5, 92.5], foot: 6, covered: 0, bare: 0, own: 20, neighbours: 240)
    private static let sites = [nijo, otori]

    // MARK: - Read-only shared fixtures (decision 2476)

    private struct ValueBox<Value>: @unchecked Sendable { let value: Value }

    private enum SiteKey: Int, CaseIterable, Sendable {
        case nijo, otori

        var landmark: Map3DLandmarkRegistration {
            switch self {
            case .nijo: Map3DNijoCastle.registration
            case .otori: Map3DOtoriTaisha.registration
            }
        }

        var surveyed: Map3DSurveyedGround {
            switch self {
            case .nijo: Map3DNijoCastle.ground
            case .otori: Map3DOtoriTaisha.ground
            }
        }

        var box: [Float] {
            switch self {
            case .nijo: [-256.23, 256.23, -193.47, 193.47]
            case .otori: [-123, 123, -92.5, 92.5]
            }
        }

        var foot: Float {
            switch self {
            case .nijo: 32
            case .otori: 6
            }
        }

        var bareLimit: Int {
            switch self {
            case .nijo: 0
            case .otori: 3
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
            #if os(macOS)
            thread.qualityOfService = .userInitiated
            #endif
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
            #if os(macOS)
            thread.qualityOfService = .userInitiated
            #endif
            thread.start()
        }
        group.wait()
        if let failure = state.failure { throw failure }
        return state.results.map { $0! }
    }

    private struct BoughtData {
        let world: GameWorld
        let frame: RealWorldFrame
        let builders: [SiteKey: Map3DScene.Builder]
    }

    /// Read-only Kansai start-0 world, per-site levelled builders, base map,
    /// landmark meshes and solids, cancellable parallel 3D prop scenes, and
    /// lazily laid JR Hanwa / Haruka world + per-site builders.
    @MainActor
    private final class Cache {
        let ground: OverseasGround
        let start0World: GameWorld
        let start0Frame: RealWorldFrame
        let builders: [SiteKey: Map3DScene.Builder]
        let baseMap: BaseMapTiles
        let models: [SiteKey: (near: LandmarkMesh, far: LandmarkMesh)]
        let solids: [SiteKey: (near: Solid, far: Solid)]
        let propScenes: [SiteKey: Pending<Map3DScene>]
        private var bought: BoughtData?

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

            let built = try Map3DDecision2324LandmarksTests.parallel(SiteKey.allCases.count, limit: 2) { index -> ValueBox<Map3DScene.Builder> in
                let site = SiteKey.allCases[index]
                return ValueBox(value: Map3DDecision2324LandmarksTests.makeBuilder(site.landmark, ground: ground, world: world, frame: frame))
            }
            var models: [SiteKey: (near: LandmarkMesh, far: LandmarkMesh)] = [:]
            for site in SiteKey.allCases {
                models[site] = (site.landmark.model(full: true), site.landmark.model(full: false))
            }
            let solidSpecs: [(SiteKey, Bool, LandmarkMesh)] = SiteKey.allCases.flatMap { site -> [(SiteKey, Bool, LandmarkMesh)] in
                let pair = models[site]!
                return [(site, true, pair.near), (site, false, pair.far)]
            }
            let builtSolids = try Map3DDecision2324LandmarksTests.parallel(solidSpecs.count, limit: 4) { index -> ValueBox<Solid> in
                ValueBox(value: Solid(solidSpecs[index].2))
            }
            var builders: [SiteKey: Map3DScene.Builder] = [:]
            var solids: [SiteKey: (near: Solid, far: Solid)] = [:]
            var propScenes: [SiteKey: Pending<Map3DScene>] = [:]
            for (index, site) in SiteKey.allCases.enumerated() {
                let builder = built[index].value
                builders[site] = builder
                solids[site] = (builtSolids[index * 2].value, builtSolids[index * 2 + 1].value)
                let region = builder.region, originX = builder.originX, originY = builder.originY
                let heights = ground.heights, water = ground.water
                propScenes[site] = Pending { isCancelled in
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

        func builderCopy(for site: SiteKey) -> Map3DScene.Builder {
            var copy = builders[site]!
            copy.shared = Map3DSharedBuild()
            return copy
        }

        /// A game on Kansai's map with the two lines past Otori Taisha laid
        /// whole, built once and reused read-only with per-site builders.
        func boughtData() async throws -> BoughtData {
            if let bought { return bought }
            let session = try KansaiRailwaysTests.kansai(balance: Money(10_000_000_000_000), rules: .realistic)
            session.news.isDemo = true
            let outcome = await session.layDemoRealLines(in: WorldRegion(bounds: session.world.bounds), routes: .max, anyWidth: true) {
                ["jrwest|R", "jrwest|HRK"].contains($0.lineKey)
            }
            _ = session.kept()
            let message = session.message?.text ?? ""
            XCTAssertEqual(outcome?.lines, 2, message)
            let world = session.world
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let ground = self.ground
            let workerBudget = max(1, min(SiteKey.allCases.count, 4 - activePropWorkers))
            let built = try Map3DDecision2324LandmarksTests.parallel(SiteKey.allCases.count, limit: workerBudget) { index -> ValueBox<Map3DScene.Builder> in
                let site = SiteKey.allCases[index]
                return ValueBox(value: Map3DDecision2324LandmarksTests.makeBuilder(site.landmark, ground: ground, world: world, frame: frame))
            }
            var builders: [SiteKey: Map3DScene.Builder] = [:]
            for (site, box) in zip(SiteKey.allCases, built) { builders[site] = box.value }
            let data = BoughtData(world: world, frame: frame, builders: builders)
            bought = data
            return data
        }

        func boughtBuilderCopy(for site: SiteKey, in bought: BoughtData) -> Map3DScene.Builder {
            var copy = bought.builders[site]!
            copy.shared = Map3DSharedBuild()
            return copy
        }

        func cancelAndWait() {
            for pending in propScenes.values { pending.cancel() }
            for pending in propScenes.values { pending.waitAndClear() }
            bought = nil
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
            let perSite: [(expected: Int, corners: [(actual: Float, expected: Float)], grid: [Float])]
        }

        let start0 = StartSample(start: 0, perSite: SiteKey.allCases.map { site in
            Self.sampleGround(site: site, builder: cache.builders[site]!, frame: cache.start0Frame)
        })
        let restStarts = Array(1..<ground.layout.starts.count)
        let workerBudget = max(1, 4 - cache.activePropWorkers)
        let rest = try Self.parallel(restStarts.count, limit: workerBudget) { offset -> StartSample in
            let start = restStarts[offset]
            var world = GameWorld.newOverseasGame(ground, start: start)
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let perSite = SiteKey.allCases.map { site in
                let builder = Self.makeBuilder(site.landmark, ground: ground, world: world, frame: frame)
                return Self.sampleGround(site: site, builder: builder, frame: frame)
            }
            return StartSample(start: start, perSite: perSite)
        }
        let allStarts = [start0] + rest
        for (siteIndex, site) in Self.sites.enumerated() {
            var seen = Set<[Float]>()
            for sample in allStarts {
                let entry = sample.perSite[siteIndex]
                XCTAssertEqual(entry.corners.count, entry.expected, site.landmark.id)
                for corner in entry.corners {
                    XCTAssertEqual(corner.actual, corner.expected, accuracy: 0.001, "\(site.landmark.id) from \(sample.start)")
                }
                seen.insert(entry.grid)
            }
            XCTAssertEqual(seen.count, 1, site.landmark.id)
            print("DECISION-2324 \(site.landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every beginning")
        }
    }

    func testNijoCastleOnTheMap() throws {
        _ = try Self.shared()
        try Checks.checkMap(Self.nijo)
    }

    func testOtoriTaishaOnTheMap() throws {
        _ = try Self.shared()
        try Checks.checkMap(Self.otori)
    }

    /// The ground as the map lays it: none over a floor or a court, no hole
    /// beside them, nothing cut away with nothing over it.
    func testTheLaidGround() async throws {
        let cache = try Self.shared()
        let bought = try await cache.boughtData()

        struct LaidPass: Sendable {
            let full: Bool, spots: Int, over: Float, worst: (Float, Float), toes: Int, bare: Int, holes: [(Float, Float)]
        }
        struct LaidReport: Sendable {
            let id: String, name: String, stands: Bool?, foot: Float, expectedFoot: Float, bareLimit: Int, added: Bool, passes: [LaidPass]
        }

        let inputs: [(site: SiteKey, name: String, builder: ValueBox<Map3DScene.Builder>, frame: RealWorldFrame, solids: ValueBox<(near: Solid, far: Solid)>)] = SiteKey.allCases.flatMap { site in
            let solids = ValueBox(value: cache.solids[site]!)
            return [
                (site, "before", ValueBox(value: cache.builderCopy(for: site)), cache.start0Frame, solids),
                (site, "bought", ValueBox(value: cache.boughtBuilderCopy(for: site, in: bought)), bought.frame, solids),
            ]
        }
        let workerBudget = max(1, min(inputs.count, 4 - cache.activePropWorkers))
        let reports = try Self.parallel(inputs.count, limit: workerBudget) { index -> LaidReport in
            let item = inputs[index]
            let site = item.site, landmark = site.landmark, box = site.box
            var builder = item.builder.value
            let stands = builder.state.terraces.stands[landmark.id]
            let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            let added = builder.addHongKongLandmarks(frame: item.frame).contains(landmark.id)
            builder.nearMeshes = [:]
            builder.target = .near
            builder.addGround(water: false)
            let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
            let near = item.solids.value.near, far = item.solids.value.far
            let terraces = landmark.terraces

            func top(_ body: Solid, _ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ body: Solid, _ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(body, x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            struct Acc {
                var spots = 0, over = -Float.infinity, bare = 0, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0
            }
            var nearAcc = Acc(), farAcc = Acc()
            for x in stride(from: box[0] - 1.77, to: box[1] + 2, by: 1.5) {
                for y in stride(from: box[2] - 1.77, to: box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }
                    let terrace = terraces.first { $0.holds(x: x, y: y) }
                    func visit(_ body: Solid, _ acc: inout Acc) {
                        if let highest = top(body, x, y) {
                            acc.spots += 1
                            if let ground {
                                let rise = ground - highest
                                if rise > -0.02, !level(body, x, y, highest) { acc.toes += 1 } else if rise > acc.over { (acc.over, acc.worst) = (rise, (x, y)) }
                            }
                            if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) { acc.bare += 1 }
                        } else if terrace?.surface != nil {
                            return
                        } else if terrace != nil {
                            acc.bare += 1
                        } else if ground == nil {
                            acc.holes.append((x, y))
                        }
                    }
                    visit(near, &nearAcc)
                    visit(far, &farAcc)
                }
            }
            let passes = [
                LaidPass(full: true, spots: nearAcc.spots, over: nearAcc.over, worst: nearAcc.worst, toes: nearAcc.toes, bare: nearAcc.bare, holes: nearAcc.holes),
                LaidPass(full: false, spots: farAcc.spots, over: farAcc.over, worst: farAcc.worst, toes: farAcc.toes, bare: farAcc.bare, holes: farAcc.holes),
            ]
            return LaidReport(id: landmark.id, name: item.name, stands: stands, foot: foot, expectedFoot: site.foot, bareLimit: site.bareLimit, added: added, passes: passes)
        }
        for report in reports {
            XCTAssertEqual(report.stands, true)
            XCTAssertEqual(report.foot, report.expectedFoot, accuracy: 0.01, "\(report.id) \(report.name)")
            XCTAssertTrue(report.added, "\(report.id) \(report.name)")
            for pass in report.passes {
                print("DECISION-2324 \(report.id) \(report.name) \(pass.full ? "near" : "far"): \(pass.spots) spots, the laid ground \(pass.over) m over their floors at \(pass.worst), over \(pass.toes) spots of their banks' toes; \(pass.bare) bare, \(pass.holes.count) holes \(pass.holes.prefix(6))")
                XCTAssertGreaterThan(pass.spots, 12_000, report.name)
                XCTAssertLessThan(pass.over, 0, "\(report.id) \(report.name): the laid ground at \(pass.worst)")
                // Three on the line between two of the wood's triangles.
                XCTAssertLessThanOrEqual(pass.bare, report.bareLimit, "\(report.id) \(report.name): cut with nothing over it")
                XCTAssertEqual(pass.holes.count, 0, "\(report.id) \(report.name): no ground")
            }
        }
    }

    /// The castle's waters: over the model's, under the ground of their
    /// banks and its bridges.
    func testTheCastlesWaters() throws {
        let cache = try Self.shared()
        let landmark = Self.nijo.landmark
        let builder = cache.builders[.nijo]!, solids = cache.solids[.nijo]!
        let foot = landmark.baseHeight - landmark.sink
        let waterTerraces = landmark.terraces.filter { $0.surface == .water }
        var waterSpots: [(x: Float, y: Float, level: Float)] = []
        var shore = Float.infinity
        for x in stride(from: Self.nijo.box[0] + 0.3, to: Self.nijo.box[1], by: 1) {
            for y in stride(from: Self.nijo.box[2] + 0.3, to: Self.nijo.box[3], by: 1) {
                guard let water = waterTerraces.first(where: { $0.holds(x: x, y: y) }) else { continue }
                let level = water.floor(x: x, y: y)
                waterSpots.append((x, y, level))
                shore = min(shore, builder.steadyGround(x: x, z: -y) - foot - level)
            }
        }
        let spotsCount = waterSpots.count
        let frozenSpots = waterSpots
        let pairs: [(Bool, ValueBox<Solid>)] = [(true, ValueBox(value: solids.near)), (false, ValueBox(value: solids.far))]
        let workerBudget = max(1, min(pairs.count, 4 - cache.activePropWorkers))
        let results = try Self.parallel(pairs.count, limit: workerBudget) { index -> (full: Bool, under: Float, drowned: Int) in
            let (full, box) = pairs[index], body = box.value
            var under = Float.infinity, drowned = 0
            for spot in frozenSpots {
                let found = body.crossings(spot.x, spot.y).map(\.height).max()
                if let found, found < spot.level { under = min(under, spot.level - found) }
                if let found, found < spot.level, found > spot.level - 0.08 { drowned += 1 }
            }
            return (full, under, drowned)
        }
        for result in results {
            print("DECISION-2324 water \(result.full): \(spotsCount) m² of water, the model \(result.under) m or more under it, \(result.drowned) of floors awash; the ground there \(shore) m over it")
            XCTAssertGreaterThan(spotsCount, 5_000)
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
        let cache = try Self.shared()
        let baseMap = cache.baseMap, frame = cache.start0Frame
        let inputs = SiteKey.allCases.map { site -> (site: SiteKey, builder: ValueBox<Map3DScene.Builder>, body: ValueBox<Solid>) in
            (site, ValueBox(value: cache.builders[site]!), ValueBox(value: cache.solids[site]!.near))
        }
        let workerBudget = max(1, min(inputs.count, 4 - cache.activePropWorkers))
        let reports = try Self.parallel(inputs.count, limit: workerBudget) { index -> (id: String, through: [String: (steps: Int, blocked: Int)]) in
            let item = inputs[index]
            let landmark = item.site.landmark, builder = item.builder.value, body = item.body.value
            let foot = landmark.baseHeight - landmark.sink
            let map = Map3DBaseMap(tiles: baseMap, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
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
            return (landmark.id, through)
        }
        for report in reports {
            print("DECISION-2324 \(report.id) streets in it: \(report.through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(report.through.values.reduce(0) { $0 + $1.blocked }, 0, report.id)
        }
    }

    /// With the JR Hanwa Line and the Kansai Airport express laid, both still
    /// stand, on the same ground; no train comes within ten metres of the
    /// shrine's wood.
    func testBesideTheHanwaLine() async throws {
        let cache = try Self.shared()
        let bought = try await cache.boughtData()
        let snapshot = bought.world.railwaySnapshot()
        let frame = bought.frame

        struct HanwaReport: Sendable {
            let site: SiteKey, id: String, moved: Float, at: (Float, Float), under: Float, nearest: Float, stands: Bool
        }
        let inputs = SiteKey.allCases.map { site -> (site: SiteKey, before: ValueBox<Map3DScene.Builder>, after: ValueBox<Map3DScene.Builder>, nearModel: LandmarkMesh) in
            (site, ValueBox(value: cache.builders[site]!), ValueBox(value: cache.boughtBuilderCopy(for: site, in: bought)), cache.models[site]!.near)
        }
        let workerBudget = max(1, min(inputs.count, 4 - cache.activePropWorkers))
        let reports = try Self.parallel(inputs.count, limit: workerBudget) { index -> HanwaReport in
            let item = inputs[index]
            let site = item.site, landmark = site.landmark, box = site.box
            let before = item.before.value
            var after = item.after.value
            var moved = Float.zero, at: (Float, Float) = (0, 0), under = Float.zero
            for x in stride(from: box[0] - 30, through: box[1] + 30, by: 4) {
                for y in stride(from: box[2] - 30, through: box[3] + 30, by: 4) {
                    let by = abs(after.steadyGround(x: x, z: -y) - before.steadyGround(x: x, z: -y))
                    if by > moved { (moved, at) = (by, (x, y)) }
                    if abs(x) < box[1], abs(y) < box[3] { under = max(under, by) }
                }
            }
            let points = Set(item.nearModel.vertices.map { SIMD2($0.x.rounded(), $0.y.rounded()) })
            let lines = snapshot.edges.map { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }
            let nearest = lines.flatMap { line in
                zip(line, line.dropFirst()).filter { min(hypot($0.x, $0.z), hypot($1.x, $1.z)) < 500 }.flatMap { a, b in
                    points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }
                }
            }.min() ?? .infinity
            let stands = after.addHongKongLandmarks(frame: frame).contains(landmark.id)
            return HanwaReport(site: site, id: landmark.id, moved: moved, at: at, under: under, nearest: nearest, stands: stands)
        }
        for report in reports {
            print("DECISION-2324 \(report.id) bought: the ground moved \(report.moved) m at \(report.at), under it \(report.under) m, the nearest track \(report.nearest) m")
            // The ground beside a line stays the game's own: at the shrine's
            // eastern edge up to 0.8 m lower than surveyed, along its bank.
            let most: (moved: Float, under: Float) = report.site == .otori ? (1.1, 0.9) : (0.01, 0.01)
            XCTAssertLessThan(report.moved, most.moved, "\(report.id) at \(report.at)")
            XCTAssertLessThan(report.under, most.under, report.id)
            XCTAssertTrue(report.stands, "\(report.id): gone with the line bought")
            if report.site == .otori {
                XCTAssertLessThan(report.nearest, 60, "the Hanwa Line is beside it")
                XCTAssertGreaterThan(report.nearest, 10)
            }
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        let cache = try Self.shared()
        let frame = cache.start0Frame
        for site in SiteKey.allCases {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = cache.builderCopy(for: site)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id), stands, "\(site.landmark.id) \(kind)")
            }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in either; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        let cache = try Self.shared()
        for site in SiteKey.allCases {
            let landmark = site.landmark
            let scene = try cache.propScenes[site]!.take()
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = cache.solids[site]!.near, standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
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

    private nonisolated static func sampleGround(site: SiteKey, builder: Map3DScene.Builder, frame: RealWorldFrame)
        -> (expected: Int, corners: [(actual: Float, expected: Float)], grid: [Float]) {
        var builder = builder
        let surveyed = site.surveyed, box = site.box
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
