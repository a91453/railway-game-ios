import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 829: Hong Kong's South Island Line and Tung Chung Line are
/// bought with their real depots, as Taiwan's lines are. Before, neither
/// had one: the trains the timetable leaves without service stood at
/// platforms, and each night some waited on one another until the rule
/// for a line without a depot (decision 816) moved them.
@MainActor
final class HongKongDepotTests: XCTestCase {
    // MARK: - Shared read-only base sessions, concurrent day simulations, and teardown (decision 2547)

    private struct BoughtLine {
        let line: RealBranchLine
        let offer: RealLineOffer
        let acquired: Bool
        let message: String?
        let session: GameSession
    }

    private enum SimKey: Hashable, Sendable {
        case silNight
        case silPeak
        case tclDay
    }

    private enum SimOutcome: Sendable {
        case silNight(
            finalSeconds: Int64,
            depot: StationID,
            ends: Set<StationID>,
            nightTrains: [(name: String, at: [StationID], stationNames: [String])],
            missed: [Int]
        )
        case silPeak(
            finalSeconds: Int64,
            isTrafficControlEnabled: Bool,
            blockSections: Bool,
            missed: [String],
            deadlocked: [TrainID]
        )
        case tclDay(
            finalSeconds: Int64,
            isTrafficControlEnabled: Bool,
            worstCount: Int,
            worstAt: Int64
        )
    }

    private final class SimRunner: @unchecked Sendable {
        private let state = NSCondition()
        private var outcomes: [SimKey: Result<SimOutcome, any Error>] = [:]
        private var started: Set<SimKey> = []
        private var activeThreads = 0
        private var cancelled = false

        func hasStarted(_ key: SimKey) -> Bool {
            state.withLock { started.contains(key) }
        }

        func startLane(_ keys: [SimKey], _ jobs: [@Sendable (_ isCancelled: @escaping @Sendable () -> Bool) throws -> SimOutcome]) {
            state.withLock {
                for key in keys { started.insert(key) }
                activeThreads += 1
            }
            let thread = Thread { [self] in
                for (key, job) in zip(keys, jobs) {
                    if state.withLock({ cancelled }) { break }
                    let result = Result { try job { [self] in state.withLock { cancelled } } }
                    state.withLock {
                        if !cancelled { outcomes[key] = result }
                        state.broadcast()
                    }
                }
                state.withLock {
                    activeThreads -= 1
                    state.broadcast()
                }
            }
            thread.stackSize = 16 << 20
            #if os(macOS)
            thread.qualityOfService = .userInitiated
            #endif
            thread.start()
        }

        func take(_ key: SimKey) throws -> SimOutcome {
            state.lock()
            defer { state.unlock() }
            while outcomes[key] == nil {
                guard activeThreads > 0 else { throw CancellationError() }
                state.wait()
            }
            return try outcomes.removeValue(forKey: key)!.get()
        }

        func end() {
            state.lock()
            defer { state.unlock() }
            cancelled = true
            while activeThreads > 0 { state.wait() }
            outcomes = [:]
            started = []
            cancelled = false
        }
    }

    private static var testsRun = 0
    private static var cachedGround: OverseasGround?
    private static var cachedRailways: RealRailways?
    private static var openedSession: GameSession?
    private static var boughtTCL: BoughtLine?
    private static let simulations = SimRunner()

    override func setUp() async throws {
        Self.testsRun += 1
        // Pre-launch the three independent full-day simulations across two
        // worker lanes only when running multiple tests in this class (never
        // on a single-test cold run).
        if Self.testsRun == 2 {
            try Self.startSimulationsAhead()
        }
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            simulations.end()
            boughtTCL = nil
            openedSession = nil
            cachedRailways = nil
            cachedGround = nil
            testsRun = 0
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func ground() throws -> OverseasGround {
        if let cachedGround { return cachedGround }
        let loaded = try HongKongMapTests.ground()
        cachedGround = loaded
        return loaded
    }

    private static func railways() throws -> RealRailways {
        if let cachedRailways { return cachedRailways }
        let loaded = try HongKongRailwaysTests.railways()
        cachedRailways = loaded
        return loaded
    }

    /// A copy of Hong Kong's launcher session (`HongKongMapTests.hongKong()`),
    /// opened once per class and kept without background look-ahead.
    private static func hongKongCopy() throws -> GameSession {
        if let openedSession { return openedSession.copy().kept() }
        let ground = try ground()
        var world = GameWorld.newOverseasGame(ground, balance: Money(100_000_000_000))
        XCTAssertNotNil(ground.heights)
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        session.news.isDemo = false
        _ = session.realRailwayTraces
        _ = session.buyableRealLines
        let kept = session.kept()
        openedSession = kept
        return kept.copy().kept()
    }

    /// Equivalent to ``DepotReturnReportTests/hongKongBought(_:rules:sharingCorridors:)``
    /// reusing the class's cached Hong Kong ground and railways.
    private static func hongKongBoughtWorld(_ id: String, rules: NewGameRules) throws -> GameWorld {
        let ground = try ground()
        var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000_000))
        var options = NewGameOptions()
        options.rules = rules
        options.apply(to: &world)
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.sharesCorridors = true
        session.railways = try railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:\(id)" }, "hkmtr:\(id) is not on sale")
        let offer = session.realLineOffer(for: line)
        XCTAssertTrue(session.acquireRealLine(offer), "hkmtr:\(id): \(offer.problem ?? session.message?.text ?? "")")
        return session.kept().world
    }

    /// Tung Chung Line bought on `hongKongCopy()`: shared read-only between
    /// `testTheTungChungLineIsBoughtWithSiuHoWanDepot` and
    /// `testSiuHoWansWyeFallsAtTheLinesGrade`.
    private static func tungChungBought() throws -> BoughtLine {
        if let boughtTCL { return boughtTCL }
        let session = try hongKongCopy()
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:TCL" }, "TCL is on sale")
        let offer = session.realLineOffer(for: line)
        let acquired = session.acquireRealLine(offer)
        let message = session.message?.text
        let kept = session.kept()
        let result = BoughtLine(line: line, offer: offer, acquired: acquired, message: message, session: kept)
        boughtTCL = result
        return result
    }

    /// Starts the three independent day simulations across two worker lanes:
    /// Lane 1 runs the critical-path TCL simple day (~150 s), while Lane 2 runs
    /// SIL realistic night (~30 s) then SIL simple peak (~60 s) sequentially so
    /// total concurrency stays capped at 2 workers without extending wall time.
    private static func startSimulationsAhead() throws {
        if !simulations.hasStarted(.tclDay) {
            let tclWorld = try hongKongBoughtWorld("TCL", rules: .simple)
            simulations.startLane([.tclDay], [
                { isCancelled in try Self.runTclDay(tclWorld, isCancelled: isCancelled) },
            ])
        }
        if !simulations.hasStarted(.silNight), !simulations.hasStarted(.silPeak) {
            let silNightWorld = try hongKongBoughtWorld("SIL", rules: .realistic)
            let silPeakWorld = try hongKongBoughtWorld("SIL", rules: .simple)
            simulations.startLane([.silNight, .silPeak], [
                { isCancelled in try Self.runSilNight(silNightWorld, isCancelled: isCancelled) },
                { isCancelled in try Self.runSilPeak(silPeakWorld, isCancelled: isCancelled) },
            ])
        }
    }

    nonisolated private static func runSilNight(_ initial: GameWorld, isCancelled: () -> Bool) throws -> SimOutcome {
        var world = initial
        let line = try XCTUnwrap(world.lines.first { $0.hasRuns })
        let depot = try XCTUnwrap(line.depots.first, "bought with its depot")
        world.setSpeed(.fast)
        while world.clock.now.seconds < GameTime.secondsPerDay + 3 * 3_600 {
            if isCancelled() { throw CancellationError() }
            try world.advance(ticks: 1)
        }
        let ends: Set<StationID> = [line.stops[0], line.stops[line.stops.count - 1]]
        let nightTrains: [(name: String, at: [StationID], stationNames: [String])] = world.trains.map { train in
            let at = world.stationsStoppedAt(by: train.id)
            return (train.name, at, at.compactMap { world.station(id: $0)?.name })
        }
        while world.clock.now.seconds < GameTime.secondsPerDay + 7 * 3_600 {
            if isCancelled() { throw CancellationError() }
            try world.advance(ticks: 1)
        }
        let now = world.clock.now
        let bought = try XCTUnwrap(world.line(id: line.id))
        let missed = RunsNotSent.on(1, of: bought, at: now).filter { bought.runs[$0].start(onDay: 1) % GameTime.secondsPerDay < 7 * 3_600 - 600 }
        return .silNight(finalSeconds: now.seconds, depot: depot, ends: ends, nightTrains: nightTrains, missed: missed)
    }

    nonisolated private static func runTclDay(_ initial: GameWorld, isCancelled: () -> Bool) throws -> SimOutcome {
        var world = initial
        let controlled = world.isTrafficControlEnabled
        world.setSpeed(.normal)
        var worst: (count: Int, at: Int64) = (0, 0)
        while world.clock.now.seconds < 24 * 3_600 + 1_800 {
            if isCancelled() { throw CancellationError() }
            try world.advance(ticks: 1)
            let stuck = world.deadlockedTrains().count
            if stuck > worst.count { worst = (stuck, world.clock.now.seconds) }
        }
        return .tclDay(finalSeconds: world.clock.now.seconds, isTrafficControlEnabled: controlled, worstCount: worst.count, worstAt: worst.at)
    }

    nonisolated private static func runSilPeak(_ initial: GameWorld, isCancelled: () -> Bool) throws -> SimOutcome {
        var world = initial
        let controlled = world.isTrafficControlEnabled
        let blocks = world.blockSections
        world.setSpeed(.normal)
        let end = GameTime.secondsPerDay + 10 * 3_600
        while world.clock.now.seconds < end {
            if isCancelled() { throw CancellationError() }
            try world.advance(ticks: 1)
        }
        let lineID = try XCTUnwrap(world.acquisition(of: "hkmtr:SIL")?.line, "SIL is bought")
        let line = try XCTUnwrap(world.line(id: lineID))
        let missed = RunsNotSent.on(1, of: line, at: world.clock.now).map { line.runs[$0].start(onDay: 1) % GameTime.secondsPerDay }
        let formatted = missed.map { "\($0 / 3_600):\($0 % 3_600 / 60)" }
        return .silPeak(
            finalSeconds: world.clock.now.seconds,
            isTrafficControlEnabled: controlled,
            blockSections: blocks,
            missed: formatted,
            deadlocked: world.deadlockedTrains()
        )
    }

    private func offer(_ id: String, in session: GameSession) throws -> RealLineOffer {
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:\(id)" }, "\(id) is on sale")
        return session.realLineOffer(for: line)
    }

    private func bought(_ id: String, in world: GameWorld) throws -> ServiceLine {
        let line = try XCTUnwrap(world.acquisition(of: "hkmtr:\(id)")?.line, "\(id) is bought")
        return try XCTUnwrap(world.line(id: line))
    }

    /// How far, in metres, the bought depot's station stands from a real
    /// place.
    private func metres(from depot: Station, to place: (latitude: Double, longitude: Double), in world: GameWorld) throws -> Double {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let there = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        let dx = Double(depot.point.x) - there.x, dy = Double(depot.point.y) - there.y
        return (dx * dx + dy * dy).squareRoot() / Double(WorldCoordinate.unitsPerMetre)
    }

    /// Wong Chuk Hang Depot, south-west of the viaduct east of Wong Chuk
    /// Hang station: a siding for each of the line's ten trains.
    func testTheSouthIslandLineIsBoughtWithWongChukHangDepot() throws {
        let session = try Self.hongKongCopy()
        let offer = try offer("SIL", in: session)
        let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        let depot = try XCTUnwrap(acquisition.depot, "bought with its depot")
        XCTAssertEqual(depot.name, "黃竹坑車廠")
        XCTAssertEqual(depot.platforms.count, RealLineDepotSite.wongChukHang.sidings)
        XCTAssertEqual(depot.platforms.count, acquisition.trains.count)
        XCTAssertNil(acquisition.moreDepots)
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        _ = session.kept()

        let world = session.world
        let line = try bought("SIL", in: world)
        XCTAssertEqual(line.depots.count, 1)
        let station = try XCTUnwrap(line.depots.first.flatMap { world.station(id: $0) })
        XCTAssertEqual(station.name, "黃竹坑車廠")
        // The real depot building's middle (OpenStreetMap way 454129803).
        XCTAssertLessThan(try metres(from: station, to: (22.246557, 114.168178), in: world), 500)
    }

    /// Siu Ho Wan Depot, between Sunny Bay and Tung Chung, north of the
    /// line: on the first track's side, where no depot was laid before.
    /// The trains the timetable leaves overnight between the ends start
    /// in it, and the line runs no positioning runs of the timetable's.
    func testTheTungChungLineIsBoughtWithSiuHoWanDepot() throws {
        let result = try Self.tungChungBought()
        let offer = result.offer
        let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        let depot = try XCTUnwrap(acquisition.depot, "bought with its depot")
        XCTAssertEqual(depot.name, "小蠔灣車廠")
        XCTAssertEqual(depot.platforms.count, RealLineDepotSite.siuHoWan.sidings)
        XCTAssertEqual(depot.platforms.count, acquisition.trains.count)
        XCTAssertTrue(result.acquired, result.message ?? "")

        let session = result.session
        let world = session.world
        let line = try bought("TCL", in: world)
        XCTAssertEqual(line.depots.count, 1)
        let station = try XCTUnwrap(line.depots.first.flatMap { world.station(id: $0) })
        XCTAssertEqual(station.name, "小蠔灣車廠")
        // The middle of the real covered stabling tracks (ways 453753728
        // to 453753731).
        XCTAssertLessThan(try metres(from: station, to: (22.307868, 113.982615), in: world), 500)

        let runs = try XCTUnwrap(session.railways?.metroRuns["hkmtr:TCL"])
        let between = runs.overnight.filter { $0.key != runs.stops.first && $0.key != runs.stops.last }.values.reduce(0, +)
        XCTAssertGreaterThan(between, 0)
        XCTAssertEqual(world.trains.count { world.stationsStoppedAt(by: $0.id).contains(station.id) }, between)
        let positioning = runs.runs.count { $0.positioning || $0.train == "回送" }
        XCTAssertGreaterThan(positioning, 0)
        XCTAssertEqual(line.runs.count, runs.runs.count - positioning)
    }

    /// Decision 1846: Siu Ho Wan's wye, 900 m from its platforms, falls as
    /// far as the line's own 25 ‰ lets it along its track (122 m; its
    /// chord is 99 m), as before decision 1767: measured by its chord, it
    /// fell 20 ‰ and its foot stood half a metre higher (the placement
    /// audit's D5 of Hong Kong, 4 to 5).
    func testSiuHoWansWyeFallsAtTheLinesGrade() throws {
        let result = try Self.tungChungBought()
        let line = result.line
        XCTAssertTrue(result.acquired, result.message ?? "")
        let world = result.session.world
        let depot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == "小蠔灣車廠" })
        let reach = 1_000 * Double(WorldCoordinate.unitsPerMetre)
        let grades = world.railwaySnapshot().edges.filter { alignment in
            [alignment.geometry.points.first, alignment.geometry.points.last].contains { point in
                point.map { hypot(Double($0.x - depot.point.x), Double($0.y - depot.point.y)) <= reach } ?? false
            }
        }.map { abs(Double($0.steepestGrade.rise)) / Double($0.steepestGrade.run) }
        let steepest = try XCTUnwrap(grades.max())
        XCTAssertGreaterThan(steepest, 0.023, "the wye's arm falls as far as it may")
        XCTAssertLessThanOrEqual(steepest, line.rulingGrade, "and within the line's grade")
    }

    /// The Tung Chung Line's depot is laid whichever of the three lines
    /// beside one another to the airport is bought first.
    /// LANE-SHARED-ISLAND (decision 753, later): bought before the Airport
    /// Express, which now runs on its north side between it and the
    /// depot: as the three are sold together (decision 862, the Tung Chung
    /// Line first), and with the Disneyland Resort Line first.
    func testTheDepotIsLaidBesideTheAirportExpress() throws {
        let session = try Self.hongKongCopy()
        for id in ["DRL", "TCL", "AEL"] {
            let offer = try offer(id, in: session)
            XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")")
        }
        _ = session.kept()
        let world = session.world
        let line = try bought("TCL", in: world)
        XCTAssertEqual(line.depots.compactMap { world.station(id: $0)?.name }, ["小蠔灣車廠"])
        // The other two have none of their own (decision 829).
        for id in ["AEL", "DRL"] {
            let other = try bought(id, in: world)
            XCTAssertEqual(other.depots, [])
        }
    }

    /// The South Island Line's first night under the realistic rules:
    /// by three in the morning every train stands in the depot or at an
    /// end of the line, none between, and the next morning's first runs
    /// leave. Half a minute.
    func testTheNightsTrainsStandInTheDepot() throws {
        let outcome: SimOutcome
        if Self.simulations.hasStarted(.silNight) {
            outcome = try Self.simulations.take(.silNight)
        } else {
            let world = try Self.hongKongBoughtWorld("SIL", rules: .realistic)
            outcome = try Self.runSilNight(world, isCancelled: { false })
        }
        guard case .silNight(let finalSeconds, let depot, let ends, let nightTrains, let missed) = outcome else {
            return XCTFail("unexpected simulation outcome")
        }
        XCTAssertGreaterThanOrEqual(finalSeconds, GameTime.secondsPerDay + 7 * 3_600)
        var inDepot = 0
        for train in nightTrains {
            XCTAssertTrue(train.at.contains(depot) || !ends.isDisjoint(with: train.at), "\(train.name) stands at \(train.stationNames)")
            inDepot += train.at.contains(depot) ? 1 : 0
        }
        XCTAssertGreaterThan(inDepot, 0)
        // The second morning's first hour of runs all leave.
        XCTAssertEqual(missed, [])
    }

    /// Decisions 836 and 850: the Tung Chung Line's first day under a new
    /// game's rules (simple, traffic control on), to half past midnight.
    /// At 14:25 an empty run to Siu Ho Wan, following a service waiting at
    /// Sunny Bay for the Tung Chung platform, claimed the crossover into
    /// the depot ten minutes ahead of itself; the train on that platform,
    /// with no service, waited for it to leave, and six trains stood
    /// deadlocked, on and off, for 17 minutes (decision 836). Since
    /// decision 849, at 00:03 and 00:10 of every night the same held
    /// trains at Tung Chung that were due out, for Hong Kong or for the
    /// depot: five trains, a minute each time (decision 850). None is
    /// deadlocked all day. About two minutes.
    func testTheTungChungLineFirstDayHasNoDeadlock() throws {
        let outcome: SimOutcome
        if Self.simulations.hasStarted(.tclDay) {
            outcome = try Self.simulations.take(.tclDay)
        } else {
            let world = try Self.hongKongBoughtWorld("TCL", rules: .simple)
            outcome = try Self.runTclDay(world, isCancelled: { false })
        }
        guard case .tclDay(let finalSeconds, let controlled, let worstCount, let worstAt) = outcome else {
            return XCTFail("unexpected simulation outcome")
        }
        XCTAssertGreaterThanOrEqual(finalSeconds, 24 * 3_600 + 1_800)
        XCTAssertTrue(controlled, "a new game's rules keep traffic control on")
        XCTAssertEqual(worstCount, 0, "\(worstCount) trains deadlocked at \(worstAt / 3_600):\(worstAt % 3_600 / 60)")
    }

    /// Decision 849: under a new game's rules (traffic control, no block
    /// sections) the South Island Line sends every run of the second
    /// day's morning peak out of Admiralty. A train leaving Ocean Park took
    /// Admiralty's crossovers for the whole four minutes to get there, and
    /// the trains due out waited behind it: 13 runs from 08:27 to 09:36
    /// were not sent before a train came in took its route only near the
    /// home signal.
    func testTheSouthIslandLineMorningPeakSendsEveryRun() throws {
        let outcome: SimOutcome
        if Self.simulations.hasStarted(.silPeak) {
            outcome = try Self.simulations.take(.silPeak)
        } else {
            let world = try Self.hongKongBoughtWorld("SIL", rules: .simple)
            outcome = try Self.runSilPeak(world, isCancelled: { false })
        }
        guard case .silPeak(let finalSeconds, let controlled, let blocks, let missed, let deadlocked) = outcome else {
            return XCTFail("unexpected simulation outcome")
        }
        XCTAssertGreaterThanOrEqual(finalSeconds, GameTime.secondsPerDay + 10 * 3_600)
        XCTAssertTrue(controlled, "a new game's rules keep traffic control on")
        XCTAssertFalse(blocks, "a new game's simple rules have no block sections")
        XCTAssertEqual(missed, [], "runs of the second morning not sent")
        XCTAssertEqual(deadlocked, [])
    }
}
