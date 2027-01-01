import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2305: JR's Kansai Airport Line and Nankai's Airport Line on the
/// one pair of tracks of Sky Gate Bridge R, whichever company is bought
/// first: no second viaduct over the sea, each line at its own platforms at
/// both ends, the one bought second removed and bought again onto it, and a
/// train on its way over the turnouts waited for.
@MainActor
final class KansaiSkyGateSharedTrackTests: XCTestCase {
    private static let jr = ["jrwest:R", "jrwest:S"], nankai = ["nankai:NK", "nankai:NKA"]
    private static let both = ["jrwest:S", "nankai:NKA"]
    /// The kilometre of the bridge measured, and its middle.
    private static let reach = 500.0, middle = (latitude: 34.42608633, longitude: 135.27870967)

    // MARK: - Shared purchase prefixes and parallel simulations (decision 2522)

    private struct Plan: Hashable, Sendable {
        let rules: NewGameRules
        let order: [String]

        func after(_ count: Int) -> Plan { Plan(rules: rules, order: Array(order.prefix(count))) }
        var before: Plan { after(order.count - 1) }
        func comes(before later: Plan) -> Bool {
            rules == later.rules && order.count <= later.order.count && later.after(order.count) == self
        }
    }

    private struct Purchase {
        let id: String
        let problem: String?
        let bought: Bool
        let message: String
    }

    private struct Made {
        let session: GameSession
        let purchases: [Purchase]
    }

    private struct AirportCheck: Sendable {
        let minuteOfDay: Int
        let deadlocked: [TrainID]
    }

    private static let realisticNankaiJR = Plan(rules: .realistic, order: nankai + jr)
    private static let realisticJRNankai = Plan(rules: .realistic, order: jr + nankai)
    private static let simpleJRNankai = Plan(rules: .simple, order: jr + nankai)
    private static let simpleNankaiJR = Plan(rules: .simple, order: nankai + jr)
    private static let realisticAirportRun = Plan(rules: .realistic, order: nankai + jr + ["jrwest:HRK"])

    @MainActor
    private final class Games {
        private let ground: OverseasGround
        private let blank: GameSession
        private var made: [Plan: Result<Made, any Error>] = [:]
        private var underWay: Set<Plan> = []
        private var wanted: [Plan: Bool] = [:]
        private let offers = TestBuildPool<Plan, RealLineOffer>()
        private var first: Plan?
        private var isAhead = false
        private(set) var airportDay: PlayedApart<AirportCheck?>?
        private var waitedRun: PlayedApart<Bool>?

        init() throws {
            ground = try KansaiRailwaysTests.ground()
            blank = try Self.open(rules: .realistic, on: ground).kept()
            _ = blank.realRailwayTraces
        }

        private static func open(rules: NewGameRules, on ground: OverseasGround) throws -> GameSession {
            var world = GameWorld.newOverseasGame(ground, balance: Money(400_000_000_000), start: 0)
            var options = NewGameOptions()
            options.rules = rules
            options.ground = .real
            options.apply(to: &world)
            if ground.heights != nil { try world.mapGround() }
            let session = GameSession(world: world, language: .traditionalChinese)
            session.railways = try KansaiRailwaysTests.railways()
            session.population = ground.population
            session.water = ground.water
            session.heights = ground.heights
            return session
        }

        func copy(_ session: GameSession) -> GameSession {
            let copy = blank.copy()
            copy.world = session.world
            copy.buyableRealLinesMemo = session.buyableRealLinesMemo
            return copy
        }

        func startAheadAll() {
            guard !isAhead else { return }
            isAhead = true
            for plan in [realisticAirportRun, realisticJRNankai, simpleJRNankai, simpleNankaiJR] {
                want(plan, ahead: true)
            }
            buyWhatIsLaidOut()
        }

        func prepare(_ plans: [Plan], startAhead: Bool = false) throws -> [Made] {
            for plan in plans { want(plan, ahead: false) }
            if startAhead {
                startAheadAll()
            } else if !isAhead {
                if let first {
                    if plans.contains(where: { !first.comes(before: $0) }) { startAheadAll() }
                } else if let one = plans.first(where: { !$0.order.isEmpty }) {
                    first = one
                }
            }
            buyWhatIsLaidOut()
            while plans.contains(where: { made[$0] == nil }) {
                offers.wait(forAnyOf: underWay)
                buyWhatIsLaidOut()
            }
            return try plans.map { try made[$0]!.get() }
        }

        func session(_ plan: Plan, startAhead: Bool = false) throws -> (session: GameSession, purchases: [Purchase]) {
            let built = try prepare([plan], startAhead: startAhead)[0]
            return (copy(built.session), built.purchases)
        }

        /// Advances `session.world` to 05:40 on a background thread while
        /// pumping ahead offers so the 07:05 airport simulation starts right
        /// away on another core.
        func advanceToFiveForty(_ world: GameWorld) throws -> GameWorld {
            let run = PlayedApart<Bool>(world, until: 5 * 3_600 + 40 * 60) { _, _ in true }
            waitedRun = run
            // Pump pending ahead offers while the 05:40 simulation runs so
            // `realisticAirportRun` finishes laying out and launches its
            // 07:05 `PlayedApart` immediately.
            while !underWay.isEmpty {
                offers.wait(forAnyOf: underWay)
                buyWhatIsLaidOut()
            }
            let (_, advanced) = try run.all()
            waitedRun = nil
            return advanced
        }

        func airportSimulation() throws -> (session: GameSession, purchases: [Purchase], day: PlayedApart<AirportCheck?>) {
            let built = try prepare([realisticAirportRun])[0]
            let day = airportDay ?? startAirportDay(built.session.world)
            airportDay = day
            return (built.session, built.purchases, day)
        }

        private func startAirportDay(_ world: GameWorld) -> PlayedApart<AirportCheck?> {
            PlayedApart(world, until: 7 * 3_600 + 5 * 60) { played, _ in
                guard played.clock.now.seconds >= 5 * 3_600 + 30 * 60 else { return nil }
                return AirportCheck(minuteOfDay: played.clock.now.minuteOfDay, deadlocked: played.deadlockedTrains())
            }
        }

        private func want(_ plan: Plan, ahead: Bool) {
            guard made[plan] == nil else { return }
            guard !plan.order.isEmpty else {
                made[plan] = Result {
                    let base = plan.rules == .realistic ? blank : try Self.open(rules: plan.rules, on: ground).kept()
                    return Made(session: copy(base).kept(), purchases: [])
                }
                return
            }
            want(plan.before, ahead: ahead)
            wanted[plan] = ahead && wanted[plan] != false
            layOut(plan)
        }

        private func layOut(_ plan: Plan) {
            guard let ahead = wanted[plan], let before = made[plan.before], let id = plan.order.last else { return }
            do {
                let session = try before.get().session
                let laying = session.realLineLaying
                let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(plan.order): \(id) on sale")
                underWay.insert(plan)
                offers.start(plan, ahead: ahead) { _ in laying.offer(for: real) }
            } catch {
                made[plan] = .failure(error)
                wanted[plan] = nil
            }
        }

        private func buyWhatIsLaidOut() {
            for plan in Array(underWay) where offers.isMade(plan) {
                underWay.remove(plan)
                wanted[plan] = nil
                made[plan] = Result {
                    let before = try made[plan.before]!.get()
                    let session = copy(before.session)
                    let offer = try offers.take(plan)
                    let bought = session.acquireRealLine(offer)
                    let id = plan.order.last!
                    let purchase = Purchase(id: id, problem: offer.problem, bought: bought, message: session.message?.text ?? "")
                    return Made(session: session.kept(), purchases: before.purchases + [purchase])
                }
                if plan == realisticAirportRun, airportDay == nil, let built = try? made[plan]?.get() {
                    airportDay = startAirportDay(built.session.world)
                }
            }
            for plan in Array(wanted.keys) where !underWay.contains(plan) { layOut(plan) }
        }

        func end() {
            waitedRun?.callOff()
            waitedRun = nil
            airportDay?.callOff()
            airportDay = nil
            offers.end()
            made = [:]
            underWay = []
            wanted = [:]
        }
    }

    private static var opened: Games?

    private static func games() throws -> Games {
        if let opened { return opened }
        let made = try Games()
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

    private static func checkPurchases(_ purchases: [Purchase], order: [String], file: StaticString = #filePath, line: UInt = #line) {
        for purchase in purchases {
            XCTAssertNil(purchase.problem, "\(order): \(purchase.id)", file: file, line: line)
            XCTAssertTrue(purchase.bought, "\(order): \(purchase.id): \(purchase.message)", file: file, line: line)
        }
    }

    /// The metres of track within ``reach`` of the bridge's middle, and the
    /// heights they lie at: two tracks are two kilometres.
    private static func overTheSea(_ world: GameWorld) throws -> (length: Double, heights: Set<Int64>) {
        let at = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: middle.latitude, longitude: middle.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var length = 0.0, heights: Set<Int64> = []
        for edge in world.network.edges {
            guard let geometry = world.trackGeometry(of: edge.id) else { continue }
            let start = geometry.location(at: 0).position
            let dx = Double(start.x) - at.x, dy = Double(start.y) - at.y
            guard (dx * dx + dy * dy).squareRoot() < reach * metre + Double(geometry.length) + metre else { continue }
            let step: Int64 = 5 * WorldCoordinate.unitsPerMetre
            for along in stride(from: step / 2, to: geometry.length, by: Int64.Stride(step)) {
                let point = geometry.location(at: along).position
                let east = Double(point.x) - at.x, south = Double(point.y) - at.y
                guard (east * east + south * south).squareRoot() < reach * metre else { continue }
                length += 5
                heights.insert(point.z)
            }
        }
        return (length, heights)
    }

    private static func offer(_ id: String, on session: GameSession) throws -> RealLineOffer {
        session.realLineOffer(for: try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id))
    }

    /// Both lines run over the one pair, their trains sent to no platform but
    /// their own company's.
    private func checkShared(_ session: GameSession, _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let world = session.world, sea = try Self.overTheSea(world)
        XCTAssertEqual(sea.length, 4 * Self.reach, accuracy: 30, "\(label): one pair of tracks", file: file, line: line)
        XCTAssertEqual(sea.heights, [Int64((Map3DSkyGateBridge.trackLevel * Double(WorldCoordinate.unitsPerMetre)).rounded())], label, file: file, line: line)
        XCTAssertTrue(world.deadlockedTrains().isEmpty, label, file: file, line: line)
        for id in Self.both {
            let acquisition = try XCTUnwrap(world.acquisition(of: id), "\(label) \(id)", file: file, line: line)
            let bought = try XCTUnwrap(acquisition.line.flatMap { world.line(id: $0) }, "\(label) \(id)", file: file, line: line)
            XCTAssertNotNil(world.lineJourney(bought.id), "\(label) \(id): from end to end", file: file, line: line)
            let own = Set(acquisition.track ?? [])
            var ends = 0
            for preference in bought.routePreferences {
                let name = world.station(id: bought.stops[preference.to])?.name ?? ""
                guard ["臨空城", "關西機場"].contains(name) else { continue }
                ends += 1
                let platforms = [preference.platform] + preference.alternates
                XCTAssertEqual(platforms.count, 2, "\(label) \(id): both its platforms at \(name)", file: file, line: line)
                XCTAssertTrue(platforms.allSatisfy { own.contains($0.edge) }, "\(label) \(id): its own at \(name)", file: file, line: line)
            }
            XCTAssertEqual(ends, 3, "\(label) \(id)", file: file, line: line)
        }
    }

    func testEitherCompanyFirstRunsOnTheOnePair() throws {
        let plans = [Self.realisticJRNankai, Self.realisticNankaiJR, Self.simpleJRNankai, Self.simpleNankaiJR]
        let built = try Self.games().prepare(plans)
        for (plan, item) in zip(plans, built) {
            Self.checkPurchases(item.purchases, order: plan.order)
            try checkShared(item.session, "\(plan.rules) \(plan.order)")
        }
    }

    /// The line bought second runs on the first's track, so it is the one that
    /// can be removed; bought again it takes up what it left and is back on
    /// the bridge, and the other's track lies as it did.
    /// Under either rules neither company's line holds the other's as well:
    /// Nankai's, laid first, was once found on JR's track (its shortest way to
    /// any platform at Kansai Airport), and neither could be removed.
    func testTheSecondIsRemovedAndBoughtAgainOntoIt() throws {
        let plans = [Self.realisticJRNankai, Self.realisticNankaiJR, Self.simpleNankaiJR]
        let games = try Self.games()
        let built = try games.prepare(plans)
        let pool = TestBuildPool<Int, RealLineOffer>()
        defer { pool.end() }

        var staged: [(index: Int, session: GameSession, second: String, label: String, track: [TrackEdgeID], before: [WorldCoordinate?])] = []
        for (index, (plan, item)) in zip(plans, built).enumerated() {
            Self.checkPurchases(item.purchases, order: plan.order)
            let session = games.copy(item.session)
            let order = plan.order, second = order[3], first = order[1], label = "\(plan.rules) \(order)"
            let host = try XCTUnwrap(session.world.acquisition(of: first)?.line)
            XCTAssertNotNil(session.lineRemovalRefusal(host), "\(label): the other's trains run on it")
            let guest = try XCTUnwrap(session.world.acquisition(of: second)?.line)
            XCTAssertNil(session.lineRemovalRefusal(guest), label)
            session.selectLine(guest)
            session.removeSelectedLine()
            _ = session.kept()
            XCTAssertNil(session.world.acquisition(of: second), "\(label): \(session.message?.text ?? "")")
            XCTAssertNil(session.lineRemovalRefusal(host), "\(label): nothing runs on it now")
            let track = session.world.acquisition(of: first)?.track ?? []
            let before = track.map { session.world.trackGeometry(of: $0)?.location(at: 0).position }
            let laying = session.realLineLaying
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == second }, "\([second]): \(second) on sale")
            pool.start(index, ahead: false) { _ in laying.offer(for: real) }
            staged.append((index, session, second, label, track, before))
        }

        for entry in staged {
            let offer = try pool.take(entry.index)
            XCTAssertNil(offer.problem, "\([entry.second]): \(entry.second)")
            XCTAssertTrue(entry.session.acquireRealLine(offer), "\([entry.second]): \(entry.second): \(entry.session.message?.text ?? "")")
            _ = entry.session.kept()
            let after = entry.track.map { entry.session.world.trackGeometry(of: $0)?.location(at: 0).position }
            XCTAssertEqual(after, entry.before, entry.label)
            try checkShared(entry.session, "\(entry.label) \(entry.second) again")
        }
    }

    /// While a train is on its way over where the turnouts would go the line
    /// is not sold a viaduct of its own beside the bridge: the player is told
    /// to wait, and minutes later it is sold onto it.
    func testATrainOnItsWayIsWaitedFor() throws {
        let plan = Plan(rules: .realistic, order: Self.nankai + ["jrwest:R"])
        let games = try Self.games()
        // This test runs first alphabetically and spends ~2 min advancing to
        // 05:40, so starting the other tests' offers and 07:05 simulation now
        // overlaps them completely and cancels in < 0.5 s if run alone.
        let (session, purchases) = try games.session(plan, startAhead: true)
        Self.checkPurchases(purchases, order: plan.order)
        session.world = try games.advanceToFiveForty(session.world)
        var sold = 0, waited = 0
        for _ in 0..<16 where sold == 0 || waited == 0 {
            let offer = try Self.offer("jrwest:S", on: session)
            if let acquisition = offer.acquisition {
                XCTAssertTrue(acquisition.pieces.contains { $0.gaps != nil }, "onto Nankai's track")
                sold += 1
            } else {
                XCTAssertEqual(offer.problem, GameError.trackReserved(TrainID(rawValue: 1)).playerMessage(in: .traditionalChinese))
                waited += 1
            }
            let next = session.world.clock.now.seconds + 60
            while session.world.clock.now.seconds < next { try session.world.advance(ticks: 1) }
        }
        XCTAssertGreaterThan(sold, 0)
        XCTAssertGreaterThan(waited, 0)
    }

    /// Decision 2386: both companies' lines and Haruka together. The airport
    /// lines' trains stand on the loops at Hineno and Izumisano: from either
    /// loop they go out along the track of their own way, not the one the
    /// trains from the airport come in on, where every hour from six three of
    /// Nankai's stood against each other, and later one of them ran off up the
    /// Main Line. None does through the first two hours of trains.
    func testTheAirportTrainsKeepToTheirOwnTrackAndMeetNobody() throws {
        let (session, purchases, day) = try Self.games().airportSimulation()
        Self.checkPurchases(purchases, order: Self.realisticAirportRun.order)
        let world = session.world
        for id in Self.both {
            let line = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id)
            let end = line.stops.count - 1
            let into = try XCTUnwrap(line.routePreferences.first { $0.from == end - 1 && $0.to == end }, id)
            let out = try XCTUnwrap(line.routePreferences.first { $0.from == end && $0.to == end - 1 }, id)
            let back = try XCTUnwrap(line.routePreferences.first { $0.from == end - 2 && $0.to == end - 1 }, id)
            XCTAssertNotEqual(out.platform, back.platform, "\(id): a track each way")
            // The outer loop first: farther from the main line's own platforms.
            let host = try XCTUnwrap(RealBranchLine.partingLines.first { $0.line == id }?.host)
            let theirs = try XCTUnwrap(world.acquisition(of: host)?.line.flatMap { world.line(id: $0) }, host).routePreferences.map(\.platform).filter { $0.station == line.stops[end] }
            func middle(_ platform: TrackPlatform) throws -> WorldVector {
                WorldVector(try XCTUnwrap(world.trackGeometry(of: platform.edge)).location(at: (platform.start + platform.end) / 2).position.plan)
            }
            func aside(_ platform: TrackPlatform) throws -> Double { try theirs.map { try (middle($0) - middle(platform)).length }.min() ?? 0 }
            XCTAssertEqual(into.alternates.count, 1, id)
            for inner in into.alternates { XCTAssertGreaterThan(try aside(into.platform), try aside(inner), id) }
            let length = try XCTUnwrap(line.assignedTrains.first.flatMap { world.train(id: $0)?.length }, id)
            for loop in [into.platform] + into.alternates {
                let ways = world.berths(of: line.stops[end], length: length).filter { $0.traversal.edge == loop.edge }.compactMap { berth in
                    world.preferredPath(from: .onEdge(berth.traversal, offset: berth.offset), preference: out.toPlatformAlone(out.platform), length: length)
                }
                XCTAssertFalse(ways.isEmpty, "\(id): from its loop \(loop.edge) out along its own track")
            }
        }
        let (minutes, played) = try day.all()
        XCTAssertGreaterThanOrEqual(played.clock.now.seconds, 7 * 3_600 + 5 * 60)
        for minute in minutes {
            guard let check = minute.look else { continue }
            XCTAssertEqual(check.deadlocked, [], "\(check.minuteOfDay / 60):\(check.minuteOfDay % 60)")
        }
    }

    /// Where the second cannot come onto the first's track at all, it is still
    /// sold, on a way of its own beside it, whichever it is.
    func testLaidBesideItWhereItCannotShare() throws {
        let orders = [Self.jr + Self.nankai, Self.nankai + Self.jr]
        let prefixes = orders.map { Plan(rules: .realistic, order: Array($0.prefix(3))) }
        let games = try Self.games()
        let built = try games.prepare(prefixes)
        let pool = TestBuildPool<Int, RealLineOffer>()
        defer { pool.end() }

        var staged: [(index: Int, order: [String], session: GameSession)] = []
        for (index, ((order, prefix), item)) in zip(zip(orders, prefixes), built).enumerated() {
            Self.checkPurchases(item.purchases, order: prefix.order)
            let session = games.copy(item.session)
            var laying = session.realLineLaying
            laying.sharesCorridors = false
            if let beside = RealLineLaying.corridorSpecs(of: order[3]).compactMap(\.besideHost).first { laying.lanes[order[3]] = [beside] }
            let prepared = laying
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == order[3] })
            pool.start(index, ahead: false) { _ in prepared.offer(for: real) }
            staged.append((index, order, session))
        }

        for entry in staged {
            let offer = try pool.take(entry.index)
            XCTAssertTrue(entry.session.acquireRealLine(offer), "\(entry.order): \(offer.problem ?? entry.session.message?.text ?? "")")
            _ = entry.session.kept()
            XCTAssertEqual(try Self.overTheSea(entry.session.world).length, 8 * Self.reach, accuracy: 60, "\(entry.order)")
        }
    }
}
