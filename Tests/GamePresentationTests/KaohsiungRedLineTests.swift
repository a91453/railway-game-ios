import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2476: dedicated 16 MiB stack thread for Debug-safe parallel
/// world advancement, cancellable between hours so isolated runs stop cleanly.
private final class MetroAdvancePending<Value: Sendable>: @unchecked Sendable {
    private let state = NSCondition()
    private var value: Value?, failure: (any Error)?, ended = false, unwanted = false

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

/// Decision 1640. Measure the actual stations after building on Taiwan's
/// terrain, independently of the coordinates used to lay the yards.
@MainActor
enum MetroDepotChecks {
    static func buy(
        _ id: String, names: [String], stock: String, stockNames: [String], type: TrainType, cars: Int,
        overnight: [String: Int], yards: [(name: String, end: String, latitude: Double, longitude: Double)],
        opened: GameSession? = nil
    ) throws {
        let session = try opened ?? RealLineAcquisitionTests.game(round: id, side: 1 << 21, heights: true)
        defer { _ = session.kept() }
        session.water = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
        let languages: [DisplayLanguage] = [.traditionalChinese, .english, .japanese]
        XCTAssertEqual(languages.map { line.name(in: $0) }, names)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: id), stock)
        XCTAssertEqual(languages.map { RealLineStock.lineName(ofRealLine: id, in: $0) }, stockNames)
        XCTAssertEqual(session.realLineBundle(of: line).lines.map(\.id), [id])
        let runs = try XCTUnwrap(session.railways?.metroRuns[id])
        XCTAssertEqual(runs.overnight, overnight)
        let published = runs.runs.filter { !$0.positioning && !$0.train.hasPrefix("出庫") }
        XCTAssertEqual(published.count, id == "trtc:Y" ? 587 : 955)
        XCTAssertEqual(runs.runs.filter(\.positioning).count, id == "trtc:Y" ? 14 : 4)
        if id == "trtc:Y" {
            let pullOuts = runs.runs.filter { $0.train.hasPrefix("出庫") }
            XCTAssertEqual(pullOuts.count, 9)
            XCTAssertEqual(pullOuts.filter { $0.calls.first?.station == "十四張" }.count, 5)
            XCTAssertEqual(pullOuts.filter { $0.calls.last?.station == "十四張" }.count, 4)
        }
        let offer = session.realLineOffer(for: line)
        let purchase = try XCTUnwrap(offer.acquisition, offer.problem ?? id)
        XCTAssertEqual(purchase.trainType, type)
        XCTAssertEqual(purchase.cars, cars)
        XCTAssertEqual(purchase.trains.count, overnight.values.reduce(0, +))
        let price = try XCTUnwrap(offer.price)
        XCTAssertGreaterThan(price.total, .zero)
        print("\(id) price \(price.total.moneyText)")
        let balance = session.world.economy.balance
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        XCTAssertEqual(session.world.economy.balance, balance - price.total)
        let card = try XCTUnwrap(session.lastLineAcquired)
        XCTAssertEqual(card.ends.from, runs.stops.first)
        XCTAssertEqual(card.ends.to, runs.stops.last)
        XCTAssertEqual(card.trains, purchase.trains.count)
        let world = session.world
        let bought = try XCTUnwrap(world.lines.first)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let sites = RealLineDepotSite.sites(of: id)
        XCTAssertEqual(sites.count, yards.count)
        XCTAssertEqual(bought.depots.count, yards.count)
        var expected = overnight
        for yard in yards {
            let site = try XCTUnwrap(sites.first { $0.chinese == yard.name })
            XCTAssertNil(site.beyond)
            XCTAssertTrue(site.compact)
            XCTAssertTrue(site.standsClearOfItsCrossover)
            XCTAssertEqual(site.stablesFor, yard.end)
            XCTAssertNotEqual(site.name(in: .japanese), site.name(in: .english))
            let depot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == yard.name })
            XCTAssertTrue(bought.depots.contains(depot.id))
            expected[yard.name] = expected.removeValue(forKey: yard.end)
            XCTAssertEqual(world.network.platforms(of: depot.id).count, expected[yard.name])
            let real = WorldVector(frame.worldPosition(latitude: yard.latitude, longitude: yard.longitude))
            let away = (WorldVector(depot.location) - real).length / RealLineAcquisition.metre
            print("\(yard.name) \(away) m")
            XCTAssertLessThan(away, 300)
        }
        let standing = world.trains.flatMap { world.stationsStoppedAt(by: $0.id) }.compactMap { world.station(id: $0)?.name }
        XCTAssertEqual(Dictionary(grouping: standing, by: { $0 }).mapValues(\.count), expected)
    }

    static func interchanges(
        _ id: String, _ other: String, _ third: String, shared: String,
        whileAdvancing: (() throws -> Void)? = nil
    ) throws {
        // Decision 2476: open the base world once, copy it for each purchase
        // order, and advance both 8-hour runs side by side on 16 MiB threads.
        let base = try RealLineAcquisitionTests.game(round: id, balance: Money(1_000_000_000_000), side: 1 << 23, heights: true).kept()
        var pending: [(order: [String], startClock: Int64, run: MetroAdvancePending<(world: GameWorld, completed: Bool)>)] = []
        defer {
            for item in pending { item.run.cancel() }
            for item in pending { item.run.waitAndClear() }
        }
        for order in [[id, other, third], [third, other, id]] {
            let session = base.copy()
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            _ = session.kept()
            let world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [], "\(order)")
            let stations = world.stations.filter { $0.name == shared }
            XCTAssertEqual(stations.count, 1, "\(order)")
            let station = try XCTUnwrap(stations.first)
            let gap = try XCTUnwrap(SharedStationLayoutTests.between(id, other, at: station.id, in: laid))
            XCTAssertGreaterThanOrEqual(gap.distance, 4)
            if id == "trtc:Y" {
                let terminal = world.stations.filter { $0.name == "新北產業園區" || $0.name == "新北產業園區站" }
                XCTAssertEqual(terminal.count, 1, "\(order)")
                let airport = try XCTUnwrap(SharedStationLayoutTests.between(id, third, at: try XCTUnwrap(terminal.first).id, in: laid))
                XCTAssertGreaterThanOrEqual(airport.distance, 4)
            } else {
                // The Red Line and the light rail have separate, nearby
                // stops. stacked() only compares one station's platforms.
                for (red, tram) in [("凱旋", "前鎮之星"), ("凹子底", "愛河之心")] {
                    let a = try XCTUnwrap(world.stations.first { $0.name == red })
                    let b = try XCTUnwrap(world.stations.first { $0.name == tram })
                    let first = laid.filter { $0.station == a.id && $0.line == id }.flatMap(\.points)
                    let second = laid.filter { $0.station == b.id && $0.line == third }.flatMap(\.points)
                    let distances = first.flatMap { p in second.map { q in (WorldVector(p.plan) - WorldVector(q.plan)).length } }
                    let metres = try XCTUnwrap(distances.min()) / RealLineAcquisition.metre
                    XCTAssertGreaterThanOrEqual(metres, 4, red)
                    XCTAssertLessThan(metres, 300, red)
                }
            }
            let startClock = world.clock.now.seconds
            let run = MetroAdvancePending<(world: GameWorld, completed: Bool)> { isCancelled in
                var advanced = world
                for _ in 0..<8 {
                    if isCancelled() { return (advanced, false) }
                    try advanced.advance(ticks: 60)
                }
                return (advanced, true)
            }
            pending.append((order, startClock, run))
        }
        try whileAdvancing?()
        for item in pending {
            let result = try item.run.take()
            XCTAssertTrue(result.completed, "\(item.order): 8-hour run cancelled early")
            let world = result.world
            XCTAssertGreaterThanOrEqual(world.clock.now.seconds, item.startClock + 8 * 3_600, "\(item.order)")
            for key in item.order {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: key)?.line, key)))
                XCTAssertEqual(line.depots.count, RealLineDepotSite.sites(of: key).count, key)
                XCTAssertTrue(line.runDays.contains { $0 != nil }, "\(item.order) \(key)")
            }
        }
    }
}

@MainActor
final class KaohsiungRedLineTests: XCTestCase {
    // MARK: - Read-only base session and parallel two-day runs (decision 2476)

    private struct TwoDaysCheck: Sendable {
        let hour: Int
        let deadlockedEmpty: Bool
        let missed: Int
        let totalRuns: Int
    }

    private struct TwoDaysResult: Sendable {
        let completed: Bool
        let checks: [TwoDaysCheck]
        let finalClockSeconds: Int64
        let elapsedSeconds: Double
    }

    private struct PreparedTwoDays {
        let rules: NewGameRules
        let absentFound: [String]
        let lineTier: LineAcquisition.Tier
        let lineStops: [String]
        let expectedStops: [String]
        let offerProblem: String?
        let acquisitionRunsCount: Int
        let expectedSoldCount: Int
        let acquisitionTrainsCount: Int
        let expectedTrainsCount: Int
        let acquisitionTrainType: TrainType?
        let acquisitionTier: LineAcquisition.Tier?
        let hasColor: Bool
        let priceRiders: Money?
        let expectedPriceRiders: Money
        let acquired: Bool
        let acquireMessage: String
        let boughtValue: Money
        let startClockSeconds: Int64
        let run: MetroAdvancePending<TwoDaysResult>
    }

    private static var base21Realistic: GameSession?
    private static var twoDaysRuns: [PreparedTwoDays]?
    private static var twoDaysConsumed = false

    private static func base21RealisticCopy() throws -> GameSession {
        let opened = try base21Realistic ?? RealLineAcquisitionTests.game(round: "krtc:KR", side: 1 << 21, heights: true, rules: .realistic).kept()
        base21Realistic = opened
        return opened.copy()
    }

    /// Prepares the `.simple` and `.realistic` 51-hour runs of `krtc:KR`
    /// once on `@MainActor` and starts both 51-hour loops in parallel on
    /// bounded 16 MiB stack threads (total <= 4 workers alongside
    /// `testInterchanges`'s two 8-hour runs).
    private static func prepareTwoDays() throws {
        guard twoDaysRuns == nil, !twoDaysConsumed else { return }
        let id = "krtc:KR", tier = LineAcquisition.Tier.metro
        let absent = ["trtc:R", "trtc:G", "trtc:O_XINZHUANG", "trtc:O_LUZHOU", "trtc:BL"]
        let pastAnEnd = RealLineDepotSite.sites(of: id).contains { $0.beyond != nil }
        var made: [PreparedTwoDays] = []
        do {
            for rules in [NewGameRules.simple, .realistic] {
                let session: GameSession = if rules == .realistic {
                    try base21RealisticCopy()
                } else {
                    try RealLineAcquisitionTests.game(round: id, side: 1 << 21, heights: true, rules: rules)
                }
                defer { _ = session.kept() }
                let absentFound = absent.filter { name in session.buyableRealLines.contains { $0.id == name } }
                let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) on sale")
                let runs = try XCTUnwrap(session.railways?.metroRuns[id])
                let offer = session.realLineOffer(for: line)
                let acquisition = try XCTUnwrap(offer.acquisition, id)
                let sold = runs.runs.filter { acquisition.depot == nil || pastAnEnd || !($0.positioning || $0.train == "回送") }
                let expectedRiders = LineAcquisition.value(ofDailyRiders: acquisition.dailyRiders, tier: tier)
                let acquired = session.acquireRealLine(offer)
                let acquireMessage = session.message?.text ?? ""
                let world = session.world
                let bought = try XCTUnwrap(world.acquisition(of: id))
                let lineID = try XCTUnwrap(bought.line)
                let startClock = world.clock.now.seconds
                let run = MetroAdvancePending<TwoDaysResult> { isCancelled in
                    var simulated = world
                    let started = Date()
                    var checks: [TwoDaysCheck] = []
                    for hour in 0..<51 {
                        if isCancelled() {
                            return TwoDaysResult(completed: false, checks: checks, finalClockSeconds: simulated.clock.now.seconds,
                                                 elapsedSeconds: Date().timeIntervalSince(started))
                        }
                        try simulated.advance(ticks: 60)
                        if ProcessInfo.processInfo.environment["ACQUIRE_TRACE"] != nil {
                            FileHandle.standardError.write(Data("\(id) \(rules) hour \(hour) \(String(format: "%.1f", Date().timeIntervalSince(started))) s\n".utf8))
                        }
                        guard hour == 50 || hour == 26 else { continue }
                        let deadlockedEmpty = simulated.deadlockedTrains().isEmpty
                        let ran = try XCTUnwrap(simulated.line(id: lineID))
                        let today = simulated.clock.now.seconds / GameTime.secondsPerDay
                        let missed = zip(ran.runs, ran.runDays).filter { run, day in
                            run.days & (1 << StationDemand.weekday(ofDay: today - 1)) != 0 && (day ?? -1) < today - 1
                        }.count
                        checks.append(TwoDaysCheck(hour: hour + 1, deadlockedEmpty: deadlockedEmpty, missed: missed, totalRuns: ran.runs.count))
                    }
                    return TwoDaysResult(completed: true, checks: checks, finalClockSeconds: simulated.clock.now.seconds,
                                         elapsedSeconds: Date().timeIntervalSince(started))
                }
                made.append(PreparedTwoDays(
                    rules: rules, absentFound: absentFound, lineTier: line.tier, lineStops: line.stops, expectedStops: runs.stops,
                    offerProblem: offer.problem, acquisitionRunsCount: acquisition.runs.count, expectedSoldCount: sold.count,
                    acquisitionTrainsCount: acquisition.trains.count, expectedTrainsCount: runs.overnight.values.reduce(0, +),
                    acquisitionTrainType: acquisition.trainType, acquisitionTier: acquisition.tier, hasColor: acquisition.color != nil,
                    priceRiders: offer.price?.riders, expectedPriceRiders: expectedRiders, acquired: acquired, acquireMessage: acquireMessage,
                    boughtValue: bought.value, startClockSeconds: startClock, run: run
                ))
            }
            twoDaysRuns = made
        } catch {
            for item in made { item.run.cancel() }
            for item in made { item.run.waitAndClear() }
            throw error
        }
    }

    private static func finishTwoDays() {
        if let runs = twoDaysRuns {
            for item in runs { item.run.cancel() }
            for item in runs { item.run.waitAndClear() }
        }
        twoDaysRuns = nil
        twoDaysConsumed = true
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            if let runs = twoDaysRuns {
                for item in runs { item.run.cancel() }
                for item in runs { item.run.waitAndClear() }
            }
            twoDaysRuns = nil
            twoDaysConsumed = false
            base21Realistic = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    func testRedLineDepots() throws {
        try MetroDepotChecks.buy(
            "krtc:KR", names: ["高雄捷運紅線", "Kaohsiung Metro Red Line", "高雄MRTレッドライン"],
            stock: "kaohsiung", stockNames: ["高雄捷運列車", "Kaohsiung Metro train", "高雄MRT車両"], type: .a, cars: 3,
            overnight: ["小港": 13, "岡山車站": 12, "三多商圈": 1, "楠梓科技園區": 1],
            yards: [("高雄捷運南機廠", "小港", 22.583887, 120.3321905), ("高雄捷運北機廠", "岡山車站", 22.7737285, 120.3039945)],
            opened: try Self.base21RealisticCopy()
        )
    }

    func testInterchanges() throws {
        try MetroDepotChecks.interchanges("krtc:KR", "krtc:KO", "krtc:C", shared: "美麗島") {
            try Self.prepareTwoDays()
        }
    }

    func testTwoDays() throws {
        try Self.prepareTwoDays()
        let runs = try XCTUnwrap(Self.twoDaysRuns)
        defer { Self.finishTwoDays() }
        let id = "krtc:KR"
        for item in runs {
            XCTAssertTrue(item.absentFound.isEmpty, item.absentFound.joined(separator: ", "))
            XCTAssertEqual(item.lineTier, .metro, id)
            XCTAssertEqual(item.lineStops, item.expectedStops, id)
            XCTAssertNil(item.offerProblem, "\(id): \(item.offerProblem ?? "")")
            XCTAssertEqual(item.acquisitionRunsCount, item.expectedSoldCount, id)
            XCTAssertEqual(item.acquisitionTrainsCount, item.expectedTrainsCount, id)
            XCTAssertEqual(item.acquisitionTrainType, .a, id)
            XCTAssertEqual(item.acquisitionTier, .metro, id)
            XCTAssertTrue(item.hasColor, "\(id): its official colour")
            XCTAssertEqual(item.priceRiders, item.expectedPriceRiders, id)
            XCTAssertTrue(item.acquired, "\(id): \(item.acquireMessage)")
            XCTAssertEqual(item.boughtValue, item.priceRiders, id)

            let result = try item.run.take()
            XCTAssertTrue(result.completed, "\(id) (\(item.rules)): 51-hour run cancelled early")
            XCTAssertGreaterThanOrEqual(result.finalClockSeconds, item.startClockSeconds + 51 * 3_600, "\(id) (\(item.rules))")
            XCTAssertEqual(result.checks.map(\.hour), [27, 51], "\(id) (\(item.rules))")
            for check in result.checks {
                XCTAssertTrue(check.deadlockedEmpty, "\(id) \(item.rules), hour \(check.hour)")
                XCTAssertEqual(check.missed, 0, "\(id) (\(item.rules)): hour \(check.hour), runs not sent out yesterday: \(check.missed) of \(check.totalRuns)")
            }
            FileHandle.standardError.write(Data(
                "\(id) (\(item.rules)): \(item.acquisitionTrainsCount) trains, \(item.acquisitionRunsCount) runs, 51 hours played in \(String(format: "%.1f", result.elapsedSeconds)) s\n".utf8
            ))
        }
    }
}
