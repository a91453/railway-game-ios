import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2407: four places on the overseas maps where one real line
/// passes over another (Shin-Osaka, Kyobashi, Nishikujo and Jono), bought
/// as a player buys them. Whichever is bought first, with one of them
/// alone, and with the lower one removed and bought again: the line on top
/// is the one on top in reality, by a crossing's clearance; no slope is
/// steeper than 6 %, no rail jumps; and no pier or column of the upper line
/// stands in the lower one's trains.
@MainActor
final class OverseasGradeSeparationTests: XCTestCase {
    private enum MapKind: Hashable, Sendable { case kansai, kokura }

    private struct Place: Hashable, Sendable {
        let name: String, latitude: Double, longitude: Double
        /// The lines as they are sold together.
        let upper: [String], lower: [String]
        /// Which of `upper` crosses which of `lower` there.
        let over: String, under: String
        let map: MapKind
    }

    private static let shinOsaka = Place(
        name: "新大阪", latitude: 34.7332, longitude: 135.4985,
        upper: ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK"], lower: ["osakametro:M"],
        over: "sanyoshinkansen:SYK", under: "osakametro:M", map: .kansai
    )
    private static let kyobashi = Place(
        name: "京橋", latitude: 34.6975, longitude: 135.5336,
        upper: ["keihan:KH", "keihan:KHN"], lower: ["jrwest:O"],
        over: "keihan:KH", under: "jrwest:O", map: .kansai
    )
    private static let nishikujo = Place(
        name: "西九條", latitude: 34.6821, longitude: 135.4662,
        upper: ["hanshin:HS", "hanshin:HSN", "kintetsu:A"], lower: ["jrwest:O"],
        over: "hanshin:HSN", under: "jrwest:O", map: .kansai
    )
    private static let jono = Place(
        name: "城野", latitude: 33.8621, longitude: 130.8800,
        upper: ["kitakyushumonorail:KM"], lower: ["jrkyushu:NP", "jrkyushu:NS"],
        over: "kitakyushumonorail:KM", under: "jrkyushu:NP", map: .kokura
    )

    private nonisolated static let metre = Double(WorldCoordinate.unitsPerMetre)
    private struct Rail { let line: String, points: [(x: Double, y: Double, z: Double, along: Double)] }

    // MARK: - Shared bases, shared lower prefix and parallel pipeline (decision 2522)

    private struct PurchaseCheck: Sendable {
        let requested: [String]
        let bundleIDs: [String]
        let bought: Bool
        let message: String
    }

    private struct Measurement: Sendable {
        let message: String
        let crossing: Bool?
        let railsEmpty: Bool
        let slopes: [(line: String, slope: Double)]
        let discontinuities: [(low: Double, high: Double)]
        let clearances: [Double]
        let crossings: Int
        let pierCount: Int
        let pierTopCount: Int
        let pierDistances: [(near: Double, x: Float, z: Float)]
    }

    private struct PlaceReport {
        var purchases: [PurchaseCheck] = []
        var removalLineMissing = false
        var removalMessage = ""
        var measurements: [Measurement] = []
    }

    private struct LowerKey: Hashable, Sendable {
        let map: MapKind
        let lower: [String]
    }

    private enum TaskKey: Hashable, Sendable {
        case openBase(MapKind)
        case lowerOffer(LowerKey, Int)
        case upperOffer(Place, Int)
        case rebuyOffer(Place, Int)
        case measure(Place, Int)
    }

    private enum TaskValue: Sendable {
        case opened(world: GameWorld, ground: OverseasGround)
        case offer(bundleIDs: [String], offer: RealLineBundleOffer)
        case measured(Measurement)
    }

    private struct LowerState {
        var session: GameSession
        var step: Int
        var purchases: [PurchaseCheck]
        var done: Bool
    }

    private enum Stage {
        case waitingLower
        case buyingUpper(session: GameSession, step: Int, purchases: [PurchaseCheck])
        case rebuyingLower(session: GameSession, step: Int, purchases: [PurchaseCheck], removalMissing: Bool, removalMessage: String)
        case waitingMeasures(purchases: [PurchaseCheck], removalMissing: Bool, removalMessage: String)
        case finished(Result<PlaceReport, any Error>)
    }

    @MainActor
    private final class Pipeline {
        private let pool = TestBuildPool<TaskKey, TaskValue>()
        private var bases: [MapKind: GameSession] = [:]
        private var baseUnderWay: Set<MapKind> = []
        private var lowers: [LowerKey: LowerState] = [:]
        private var lowerUnderWay: Set<LowerKey> = []
        private var places: [Place: Stage] = [:]
        private var aheadFlags: [Place: Bool] = [:]
        private var inFlight: Set<TaskKey> = []
        private var measures: [Place: [Int: Result<Measurement, any Error>]] = [:]
        private var done: Set<Place> = []
        private var first: Place?
        private var isAhead = false

        func report(for place: Place) throws -> PlaceReport {
            request(place, ahead: false)
            if !isAhead {
                if let first, first != place {
                    isAhead = true
                    for other in [kyobashi, nishikujo, jono, shinOsaka] where other != place && !done.contains(other) {
                        request(other, ahead: true)
                    }
                } else {
                    first = place
                }
            }
            pump()
            while true {
                if case .finished(let result) = places[place] {
                    places[place] = nil
                    measures[place] = nil
                    done.insert(place)
                    return try result.get()
                }
                pool.wait(forAnyOf: inFlight)
                pump()
            }
        }

        private func copy(_ session: GameSession, map: MapKind) -> GameSession {
            let base = bases[map]!
            let copy = base.copy()
            copy.world = session.world
            copy.buyableRealLinesMemo = session.buyableRealLinesMemo
            return copy
        }

        private func request(_ place: Place, ahead: Bool) {
            if let existing = aheadFlags[place] {
                aheadFlags[place] = existing && ahead
            } else {
                aheadFlags[place] = ahead
            }
            if places[place] == nil { places[place] = .waitingLower }
            ensureBase(place.map, ahead: ahead)
        }

        private func ensureBase(_ map: MapKind, ahead: Bool) {
            guard bases[map] == nil, !baseUnderWay.contains(map) else { return }
            baseUnderWay.insert(map)
            let key = TaskKey.openBase(map)
            let kokuraBalance = Money(4 * RelayKamomeTests.everyLine.amount)
            let kokuraLatitude = Map3DKokuraStation.registration.latitude
            let kokuraLongitude = Map3DKokuraStation.registration.longitude
            inFlight.insert(key)
            pool.start(key, ahead: ahead) { _ in
                switch map {
                case .kansai:
                    let ground = try KansaiRailwaysTests.ground()
                    var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000_000), start: 0)
                    if ground.heights != nil { try world.mapGround() }
                    return .opened(world: world, ground: ground)
                case .kokura:
                    let ground = try FukuokaRailwaysTests.ground()
                    var world = GameWorld.newOverseasGame(ground, balance: kokuraBalance, start: 0)
                    var options = NewGameOptions()
                    options.rules = .realistic
                    options.apply(to: &world)
                    try world.mapGround()
                    let frame = try XCTUnwrap(RealWorldFrame(world: world))
                    for (latitude, longitude) in [(kokuraLatitude, kokuraLongitude), (33.8198, 130.8773)] {
                        try Self.own(latitude: latitude, longitude: longitude, in: &world, frame: frame)
                    }
                    return .opened(world: world, ground: ground)
                }
            }
        }

        private nonisolated static func own(latitude: Double, longitude: Double, in world: inout GameWorld, frame: RealWorldFrame) throws {
            let place = frame.worldPosition(latitude: latitude, longitude: longitude)
            let target = PlanPoint(x: Int64(place.x.rounded()), y: Int64(place.y.rounded()))
            while !world.ownsGround(at: target) {
                let tile = try XCTUnwrap(world.mapTilesForSale().min { a, b in
                    let aa = world.mapArea(of: a), ba = world.mapArea(of: b)
                    let adx = Double((aa.minX + aa.maxX) / 2 - target.x), ady = Double((aa.minY + aa.maxY) / 2 - target.y)
                    let bdx = Double((ba.minX + ba.maxX) / 2 - target.x), bdy = Double((ba.minY + ba.maxY) / 2 - target.y)
                    return adx * adx + ady * ady < bdx * bdx + bdy * bdy
                })
                try world.buyMapTile(tile, passingMilestone: true)
            }
        }

        private func startMeasure(_ place: Place, stage: Int, crossing: Bool?, message: String, session: GameSession) {
            let key = TaskKey.measure(place, stage)
            guard !inFlight.contains(key), measures[place]?[stage] == nil else { return }
            let world = session.world, heights = session.heights
            let ahead = aheadFlags[place] ?? true
            inFlight.insert(key)
            pool.start(key, ahead: ahead) { _ in
                .measured(try OverseasGradeSeparationTests.analyze(place, world: world, heights: heights, crossing: crossing, message))
            }
        }

        private func nextBundle(for ids: [String], in session: GameSession) throws -> RealLineBundle? {
            for id in ids where session.world.acquisition(of: id) == nil {
                return try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, "\(id) on sale")
            }
            return nil
        }

        private func startBundleOffer(_ key: TaskKey, ids: [String], on session: GameSession, ahead: Bool) throws -> Bool {
            guard let bundle = try nextBundle(for: ids, in: session) else { return false }
            let laying = session.realLineLaying
            let bundleIDs = bundle.lines.map(\.id)
            inFlight.insert(key)
            pool.start(key, ahead: ahead) { _ in .offer(bundleIDs: bundleIDs, offer: laying.offer(for: bundle)) }
            return true
        }

        private func pump() {
            // 1. Collect finished tasks from the pool.
            for key in Array(inFlight) where pool.isMade(key) {
                inFlight.remove(key)
                switch key {
                case .openBase(let map):
                    baseUnderWay.remove(map)
                    do {
                        guard case .opened(let world, let ground) = try pool.take(key) else { continue }
                        let session = GameSession(world: world, language: .traditionalChinese)
                        session.railways = map == .kansai ? try KansaiRailwaysTests.railways() : try FukuokaRailwaysTests.railways()
                        session.population = ground.population
                        session.water = ground.water
                        session.heights = ground.heights
                        _ = session.realRailwayTraces
                        bases[map] = session.kept()
                    } catch {
                        for place in places.keys where place.map == map { places[place] = .finished(.failure(error)) }
                    }

                case .lowerOffer(let lowerKey, _):
                    lowerUnderWay.remove(lowerKey)
                    do {
                        guard case .offer(let bundleIDs, let offer) = try pool.take(key), var state = lowers[lowerKey] else { continue }
                        let bought = state.session.acquireRealLines(offer)
                        _ = state.session.kept()
                        let message = offer.problemText(in: .traditionalChinese) ?? state.session.message?.text ?? ""
                        state.purchases.append(PurchaseCheck(requested: lowerKey.lower, bundleIDs: bundleIDs, bought: bought, message: message))
                        state.step += 1
                        if try nextBundle(for: lowerKey.lower, in: state.session) == nil {
                            state.session = state.session.kept()
                            state.done = true
                        }
                        lowers[lowerKey] = state
                    } catch {
                        for place in places.keys where LowerKey(map: place.map, lower: place.lower) == lowerKey {
                            places[place] = .finished(.failure(error))
                        }
                    }

                case .upperOffer(let place, _):
                    do {
                        guard case .offer(let bundleIDs, let offer) = try pool.take(key),
                              case .buyingUpper(let session, let step, var purchases) = places[place] else { continue }
                        let bought = session.acquireRealLines(offer)
                        _ = session.kept()
                        let message = offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? ""
                        purchases.append(PurchaseCheck(requested: place.upper, bundleIDs: bundleIDs, bought: bought, message: message))
                        if try nextBundle(for: place.upper, in: session) != nil {
                            places[place] = .buyingUpper(session: session, step: step + 1, purchases: purchases)
                        } else {
                            // Stage 2: measure lowerFirst, then remove lower and start Stage 3 measure + Stage 4 rebuy.
                            startMeasure(place, stage: 1, crossing: true, message: "\(place.name)，先買下層", session: session)
                            let lowerID = try XCTUnwrap(session.world.acquisition(of: place.under)?.line)
                            session.selectLine(lowerID)
                            session.removeSelectedLine()
                            _ = session.kept()
                            let missing = session.world.line(id: lowerID) == nil
                            let removalMsg = session.message?.text ?? ""
                            startMeasure(place, stage: 2, crossing: nil, message: "\(place.name)，拆掉下層", session: session)
                            places[place] = .rebuyingLower(
                                session: session, step: 0, purchases: purchases,
                                removalMissing: missing, removalMessage: removalMsg
                            )
                        }
                    } catch {
                        places[place] = .finished(.failure(error))
                    }

                case .rebuyOffer(let place, _):
                    do {
                        guard case .offer(let bundleIDs, let offer) = try pool.take(key),
                              case .rebuyingLower(let session, let step, var purchases, let missing, let removalMsg) = places[place] else { continue }
                        let bought = session.acquireRealLines(offer)
                        _ = session.kept()
                        let message = offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? ""
                        purchases.append(PurchaseCheck(requested: place.lower, bundleIDs: bundleIDs, bought: bought, message: message))
                        if try nextBundle(for: place.lower, in: session) != nil {
                            places[place] = .rebuyingLower(
                                session: session, step: step + 1, purchases: purchases,
                                removalMissing: missing, removalMessage: removalMsg
                            )
                        } else {
                            startMeasure(place, stage: 3, crossing: true, message: "\(place.name)，先買上層", session: session)
                            places[place] = .waitingMeasures(purchases: purchases, removalMissing: missing, removalMessage: removalMsg)
                        }
                    } catch {
                        places[place] = .finished(.failure(error))
                    }

                case .measure(let place, let stage):
                    let result: Result<Measurement, any Error> = Result {
                        guard case .measured(let m) = try pool.take(key) else { throw TestBuildPool<TaskKey, TaskValue>.NeverStarted(key: key) }
                        return m
                    }
                    measures[place, default: [:]][stage] = result
                }
            }

            // 2. Advance every active place to its next pool task.
            for place in Array(places.keys) {
                let ahead = aheadFlags[place] ?? true
                guard let stage = places[place] else { continue }
                switch stage {
                case .waitingLower:
                    guard let base = bases[place.map] else { continue }
                    let lowerKey = LowerKey(map: place.map, lower: place.lower)
                    if let lowerState = lowers[lowerKey] {
                        if lowerState.done {
                            startMeasure(place, stage: 0, crossing: false, message: "\(place.name)，只有下層", session: lowerState.session)
                            let own = copy(lowerState.session, map: place.map)
                            places[place] = .buyingUpper(session: own, step: 0, purchases: lowerState.purchases)
                            kickUpper(place, session: own, step: 0, ahead: ahead)
                        } else if !lowerUnderWay.contains(lowerKey) {
                            kickLower(lowerKey, state: lowerState, ahead: ahead)
                        }
                    } else {
                        let state = LowerState(session: base.copy(), step: 0, purchases: [], done: false)
                        lowers[lowerKey] = state
                        kickLower(lowerKey, state: state, ahead: ahead)
                    }

                case .buyingUpper(let session, let step, _):
                    kickUpper(place, session: session, step: step, ahead: ahead)

                case .rebuyingLower(let session, let step, _, _, _):
                    kickRebuy(place, session: session, step: step, ahead: ahead)

                case .waitingMeasures(let purchases, let missing, let removalMsg):
                    guard let found = measures[place], (0..<4).allSatisfy({ found[$0] != nil }) else { continue }
                    places[place] = .finished(Result {
                        let list = try (0..<4).map { try found[$0]!.get() }
                        return PlaceReport(purchases: purchases, removalLineMissing: missing, removalMessage: removalMsg, measurements: list)
                    })

                case .finished:
                    break
                }
            }
        }

        private func kickLower(_ lowerKey: LowerKey, state: LowerState, ahead: Bool) {
            let key = TaskKey.lowerOffer(lowerKey, state.step)
            guard !inFlight.contains(key), !lowerUnderWay.contains(lowerKey) else { return }
            do {
                if try startBundleOffer(key, ids: lowerKey.lower, on: state.session, ahead: ahead) {
                    lowerUnderWay.insert(lowerKey)
                }
            } catch {
                for place in places.keys where LowerKey(map: place.map, lower: place.lower) == lowerKey {
                    places[place] = .finished(.failure(error))
                }
            }
        }

        private func kickUpper(_ place: Place, session: GameSession, step: Int, ahead: Bool) {
            let key = TaskKey.upperOffer(place, step)
            guard !inFlight.contains(key) else { return }
            do {
                _ = try startBundleOffer(key, ids: place.upper, on: session, ahead: ahead)
            } catch {
                places[place] = .finished(.failure(error))
            }
        }

        private func kickRebuy(_ place: Place, session: GameSession, step: Int, ahead: Bool) {
            let key = TaskKey.rebuyOffer(place, step)
            guard !inFlight.contains(key) else { return }
            do {
                _ = try startBundleOffer(key, ids: place.lower, on: session, ahead: ahead)
            } catch {
                places[place] = .finished(.failure(error))
            }
        }

        func end() {
            pool.end()
            bases = [:]
            baseUnderWay = []
            lowers = [:]
            lowerUnderWay = []
            places = [:]
            aheadFlags = [:]
            inFlight = []
            measures = [:]
            done = []
            first = nil
            isAhead = false
        }
    }

    private static var opened: Pipeline?

    private static func pipeline() -> Pipeline {
        if let opened { return opened }
        let made = Pipeline()
        opened = made
        return made
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            opened?.end()
            opened = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    func testTheShinkansenOverTheMidosujiLineAtShinOsaka() throws {
        try check(Self.shinOsaka)
    }

    func testKeihanOverTheLoopLineAtKyobashi() throws {
        try check(Self.kyobashi)
    }

    func testTheHanshinNambaLineOverTheLoopLineAtNishikujo() throws {
        try check(Self.nishikujo)
    }

    func testTheMonorailOverTheNippoLineAtJono() throws {
        try check(Self.jono)
    }

    /// The lower line alone, the upper one after it, the upper one alone
    /// (the lower removed), and the lower one bought after it.
    private func check(_ place: Place, file: StaticString = #filePath, line: UInt = #line) throws {
        let report = try Self.pipeline().report(for: place)
        for purchase in report.purchases {
            XCTAssertTrue(
                Set(purchase.bundleIDs).isSubset(of: Set(purchase.requested)),
                "\(purchase.requested) is sold with \(purchase.bundleIDs)", file: file, line: line
            )
            XCTAssertTrue(purchase.bought, "\(purchase.bundleIDs) not bought: \(purchase.message)", file: file, line: line)
        }
        XCTAssertTrue(report.removalLineMissing, report.removalMessage, file: file, line: line)
        for m in report.measurements {
            XCTAssertFalse(m.railsEmpty, m.message, file: file, line: line)
            for item in m.slopes {
                XCTAssertLessThanOrEqual(item.slope, 0.06, "\(m.message)：\(item.line) 太陡", file: file, line: line)
            }
            for item in m.discontinuities {
                XCTAssertEqual(item.high, item.low, accuracy: 0.02, "\(m.message)：軌面不連續", file: file, line: line)
            }
            for clearance in m.clearances {
                XCTAssertGreaterThanOrEqual(clearance, 6, "\(m.message)：上下層淨高不足", file: file, line: line)
            }
            if let crossing = m.crossing {
                XCTAssertEqual(m.crossings > 0, crossing, "\(m.message)：\(m.crossings) 處交叉", file: file, line: line)
            }
            XCTAssertEqual(m.pierCount, m.pierTopCount, file: file, line: line)
            for pier in m.pierDistances {
                XCTAssertGreaterThan(pier.near, 2.4, "\(m.message)：橋墩站在下層軌道上 (\(pier.x), \(pier.z))", file: file, line: line)
            }
        }
    }

    /// `crossing`: whether the two lines' track must cross there, `nil`
    /// where the removed line's track may or may not still lie.
    private nonisolated static func analyze(_ place: Place, world: GameWorld, heights: HeightGrid?, crossing: Bool?, _ message: String) throws -> Measurement {
        let m = Self.metre
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        var owner: [TrackEdgeID: String] = [:]
        for id in place.upper + place.lower { for edge in world.acquisition(of: id)?.track ?? world.trackLeft(by: id) { owner[edge] = id } }
        var rails: [Rail] = []
        var ends: [TrackNodeID: [Double]] = [:]
        var slopes: [(line: String, slope: Double)] = []
        for edge in world.network.edges {
            guard let id = owner[edge.id], let geometry = world.trackGeometry(of: edge.id) else { continue }
            let start = geometry.location(at: 0).position
            guard hypot((Double(start.x) - centre.x) / m, (Double(start.y) - centre.y) / m) < 600 + Double(geometry.length) / m + 1 else { continue }
            let points = stride(from: Int64(0), to: geometry.length + 256, by: 256).map { at -> (x: Double, y: Double, z: Double, along: Double) in
                let along = min(at, geometry.length), p = geometry.location(at: along).position
                return ((Double(p.x) - centre.x) / m, (Double(p.y) - centre.y) / m, Double(p.z) / m, Double(along) / m)
            }
            guard points.contains(where: { hypot($0.x, $0.y) < 600 }), let first = points.first, let last = points.last else { continue }
            rails.append(Rail(line: id, points: points))
            ends[edge.from, default: []].append(first.z)
            ends[edge.to, default: []].append(last.z)
            for (a, b) in zip(points, points.dropFirst()) where b.along - a.along > 1 {
                slopes.append((id, abs(b.z - a.z) / (b.along - a.along)))
            }
        }
        let discontinuities = try ends.values.map { heights in
            (low: try XCTUnwrap(heights.min()), high: try XCTUnwrap(heights.max()))
        }
        // The crossings.
        var crossings = 0
        var clearances: [Double] = []
        for upper in rails where upper.line == place.over {
            for lower in rails where lower.line == place.under {
                for (a, b) in zip(upper.points, upper.points.dropFirst()) where hypot(a.x, a.y) < 200 {
                    for (c, d) in zip(lower.points, lower.points.dropFirst()) where abs(c.x - a.x) < 10 && abs(c.y - a.y) < 10 {
                        let r = (x: b.x - a.x, y: b.y - a.y), t = (x: d.x - c.x, y: d.y - c.y), cross = r.x * t.y - r.y * t.x
                        guard abs(cross) > 1e-6 else { continue }
                        let u = ((c.x - a.x) * t.y - (c.y - a.y) * t.x) / cross, v = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / cross
                        guard (0...1).contains(u), (0...1).contains(v) else { continue }
                        crossings += 1
                        clearances.append(a.z + (b.z - a.z) * u - c.z - (d.z - c.z) * v)
                    }
                }
            }
        }
        // The scene's own piers and columns there, against the lower rails.
        let half = 320 * Self.metre
        let region = WorldRegion(minX: centre.x - half, minY: centre.y - half, maxX: centre.x + half, maxY: centre.y + half)
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: centre.x, originY: centre.y, region: region, world: world, heights: heights)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.levelGround(under: snapshot)
        builder.addGround()
        _ = builder.addTrack(snapshot)
        builder.addViaducts()
        let elevated = builder.state.elevated
        let lower = rails.filter { place.lower.contains($0.line) }.flatMap(\.points)
        let pierDistances = (zip(elevated.piers, elevated.pierTops) + builder.state.guideway.columns.map({ ($0, $0.y) })).map { foot, top in
            // Half a car (1.45 m) and half the narrowest column (0.5 m).
            let near = lower.filter { $0.z < Double(top) - 1 }.map { hypot($0.x - Double(foot.x), $0.y - Double(foot.z)) }.min() ?? .infinity
            return (near: near, x: foot.x, z: foot.z)
        }
        return Measurement(
            message: message, crossing: crossing, railsEmpty: rails.isEmpty, slopes: slopes,
            discontinuities: discontinuities, clearances: clearances, crossings: crossings,
            pierCount: elevated.piers.count, pierTopCount: elevated.pierTops.count, pierDistances: pierDistances
        )
    }
}
