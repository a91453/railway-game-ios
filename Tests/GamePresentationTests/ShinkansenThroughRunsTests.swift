import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1066 (SHINKANSEN-THROUGH): Mizuho and Sakura through trains
/// running across the Kyushu Shinkansen and the Sanyo Shinkansen
/// (Hakata–Kokura) over the shared Hakata platforms; decision 1126
/// (SHINKANSEN-THROUGH-KAGOSHIMA): from Kagoshima-Chuo, running the Kyushu
/// Shinkansen's own Mizuho and Sakura on to Kokura.
@MainActor
final class ShinkansenThroughRunsTests: XCTestCase {
    // MARK: - Shared prefix and parallel day (decision 2522)

    private struct Purchase {
        let id: String
        let problem: String?
        let bought: Bool
        let message: String
    }

    private struct Bought {
        let session: GameSession
        let purchases: [Purchase]
    }

    private struct Through {
        let kyushuRuns: [LineRun]
        let session: GameSession
        let purchases: [Purchase]
        let day: PlayedApart<String?>
    }

    private enum WorkKey: Hashable, Sendable {
        case syOffer, realisticKS
    }

    private enum WorkValue: Sendable {
        case one(RealLineOffer)
        case realisticKS(world: GameWorld, offer: RealLineBundleOffer, bundleIDs: [String])
    }

    private static var ground: OverseasGround?
    private static var blank: GameSession?
    private static var ksBought: Bought?
    private static var throughState: Through?
    private static let pool = TestBuildPool<WorkKey, WorkValue>()

    override class func tearDown() {
        MainActor.assumeIsolated {
            throughState?.day.callOff()
            throughState = nil
            pool.end()
            ksBought = nil
            blank = nil
            ground = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func sharedGround() throws -> OverseasGround {
        if let ground { return ground }
        let read = try FukuokaRailwaysTests.ground()
        ground = read
        return read
    }

    private static func openBlank() throws -> GameSession {
        if let blank { return blank }
        let ground = try sharedGround()
        var world = GameWorld.newOverseasGame(ground, balance: RelayKamomeTests.everyLine, start: 0)
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try FukuokaRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        _ = session.realRailwayTraces
        let kept = session.kept()
        blank = kept
        return kept
    }

    private static func copy(_ session: GameSession) throws -> GameSession {
        let copy = try openBlank().copy()
        copy.world = session.world
        copy.buyableRealLinesMemo = session.buyableRealLinesMemo
        return copy
    }

    private static func buyOne(_ id: String, on session: GameSession, offer: RealLineOffer) -> Purchase {
        let bought = session.acquireRealLine(offer)
        return Purchase(id: id, problem: offer.problem, bought: bought, message: session.message?.text ?? "")
    }

    private static func kyushuAlone() throws -> Bought {
        if let ksBought { return ksBought }
        let session = try openBlank().copy()
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == KyushuShinkansenTests.id }, "\(KyushuShinkansenTests.id) on sale")
        let offer = session.realLineOffer(for: real)
        let purchase = buyOne(KyushuShinkansenTests.id, on: session, offer: offer)
        let made = Bought(session: session.kept(), purchases: [purchase])
        ksBought = made
        return made
    }

    /// Starts laying out the Sanyo Shinkansen on the cached Kyushu Shinkansen
    /// session if not already started or finished.
    private static func startThroughOfferIfReady(ahead: Bool) throws {
        guard throughState == nil, let ks = ksBought else { return }
        let laying = ks.session.realLineLaying
        let syLine = try XCTUnwrap(ks.session.buyableRealLines.first { $0.id == SanyoShinkansenTests.id }, "\(SanyoShinkansenTests.id) on sale")
        pool.start(.syOffer, ahead: ahead) { _ in .one(laying.offer(for: syLine)) }
    }

    /// Completes acquiring the Sanyo Shinkansen once its offer is ready and
    /// immediately launches the 24-hour ``PlayedApart`` run.
    private static func launchThroughDayIfOfferReady() throws {
        guard throughState == nil, pool.isMade(.syOffer), let ks = ksBought else { return }
        guard case .one(let offer) = try pool.take(.syOffer) else { return }
        let session = try copy(ks.session)
        let kyushuRuns = try XCTUnwrap(session.world.line(id: try XCTUnwrap(session.world.acquisition(of: KyushuShinkansenTests.id)?.line))).runs
        let purchase = buyOne(SanyoShinkansenTests.id, on: session, offer: offer)
        let kept = session.kept()
        let day = playDay(kept.world)
        throughState = Through(kyushuRuns: kyushuRuns, session: kept, purchases: ks.purchases + [purchase], day: day)
    }

    private static func playDay(_ world: GameWorld) -> PlayedApart<String?> {
        let start = world.clock.now.seconds
        return PlayedApart(world, until: start + 24 * 3_600) { played, before in
            let dead = played.deadlockedTrains()
            guard !dead.isEmpty else { return nil }
            let minute = Int((before - start) / 60)
            let details = dead.compactMap { id -> String? in
                guard let t = played.train(id: id) else { return nil }
                let stops = played.stationsStoppedAt(by: id).compactMap { played.station(id: $0)?.name }
                let next = t.execution.flatMap { exec -> String? in
                    guard t.timetable.indices.contains(exec.stop) else { return nil }
                    return played.station(id: t.timetable[exec.stop].station)?.name
                } ?? "idle"
                return "\(t.name)@\(stops.joined(separator: "/"))->\(next) pos=\(String(describing: t.position))"
            }.joined(separator: "; ")
            return "min=\(minute) (\(minute / 60):\(String(format: "%02d", minute % 60))): \(details)"
        }
    }

    private static func through() throws -> Through {
        if let throughState { return throughState }
        _ = try kyushuAlone()
        try startThroughOfferIfReady(ahead: false)
        pool.wait(forAnyOf: [.syOffer])
        try launchThroughDayIfOfferReady()
        return try XCTUnwrap(throughState)
    }

    func testThroughRunAndDepotTiesAreIndependentOfInputOrder() {
        func run(to: Int, arriving: Int64) -> LineRun {
            LineRun(from: 0, to: to, times: [
                LineRunTime(arrival: 100, departure: 100),
                LineRunTime(arrival: arriving, departure: arriving),
            ], passes: Array(1..<to))
        }
        let runs = [run(to: 1, arriving: 200), run(to: 2, arriving: 180), run(to: 2, arriving: 210)]
        XCTAssertEqual(runs.reversed().sorted(by: ShinkansenThroughRuns.runPrecedes), runs)
        XCTAssertEqual(runs.sorted(by: ShinkansenThroughRuns.runPrecedes), runs)

        let depots = [(id: StationID(rawValue: 3), dist: 1.0), (id: StationID(rawValue: 1), dist: 2.0),
                      (id: StationID(rawValue: 2), dist: 2.0)]
        XCTAssertEqual(depots.reversed().sorted(by: ShinkansenThroughRuns.depotPrecedes).map(\.id), depots.map(\.id))
    }

    /// Buying the Kyushu Shinkansen and then the Sanyo Shinkansen creates the
    /// Mizuho/Sakura through service between Kagoshima-Chuo and Kokura (40
    /// runs a day taken from the Kyushu Shinkansen's, eight-car N700 sets,
    /// at least two minutes at Hakata), and all three lines run a full day
    /// with every run of the other two and all but three through runs sent
    /// and no long deadlock.
    func testMizuhoAndSakuraRunThroughBetweenKagoshimaChuoAndKokura() throws {
        let prep = try Self.through()
        for purchase in prep.purchases {
            XCTAssertNil(purchase.problem, "\(purchase.id)")
            XCTAssertTrue(purchase.bought, "\(purchase.id): \(purchase.message)")
        }
        let session = prep.session
        let kyushuRuns = prep.kyushuRuns
        let world = session.world

        let throughAcq = try XCTUnwrap(world.acquisition(of: ShinkansenThroughRuns.realLineID))
        let throughLine = try XCTUnwrap(world.line(id: try XCTUnwrap(throughAcq.line)))
        let ksLine = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: KyushuShinkansenTests.id)?.line)))
        let syLine = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: SanyoShinkansenTests.id)?.line)))

        XCTAssertTrue(throughLine.isHighSpeed)
        XCTAssertEqual(throughLine.stops.compactMap { world.station(id: $0)?.name }, [
            "鹿兒島中央", "川內", "出水", "新水俁", "新八代", "熊本", "新玉名", "新大牟田", "筑後船小屋", "久留米", "新鳥栖", "博多", "小倉",
        ])
        XCTAssertEqual(throughLine.runs.count, 40)
        XCTAssertEqual(throughLine.runs.filter { $0.from == 0 }.count, 20)
        // The Kyushu Shinkansen no longer runs the 40 it gave them.
        XCTAssertEqual(ksLine.runs.count, kyushuRuns.count - 40)
        // Every run runs from one end to the other and stands at Hakata
        // two minutes or more.
        let hakataIndex = 11
        for run in throughLine.runs {
            XCTAssertTrue(run.from == 0 && run.to == 12 || run.from == 12 && run.to == 0)
            let calls = run.calls(stopCount: throughLine.stops.count)
            let pos = try XCTUnwrap(calls.firstIndex(of: hakataIndex))
            XCTAssertGreaterThanOrEqual(run.times[pos].departure - run.times[pos].arrival, ShinkansenThroughRuns.hakataDwellSeconds)
        }
        XCTAssertEqual(throughLine.trains.count, 7)
        // Eight-car N700 sets.
        for id in throughLine.trains {
            let train = try XCTUnwrap(world.train(id: id))
            XCTAssertEqual(train.type, .highSpeed)
            XCTAssertEqual(train.cars, 8)
        }
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: ShinkansenThroughRuns.realLineID), Map3DKyushuN700.key)

        // Removing the Sanyo Shinkansen is refused while the through line runs on its Kokura platforms.
        XCTAssertNotNil(session.lineRemovalRefusal(syLine.id))
        XCTAssertNotNil(session.lineRemovalRefusal(ksLine.id))

        let (minutes, played) = try prep.day.all()
        XCTAssertEqual(minutes.count, 24 * 60)
        var stuck = 0, inARow = 0, longest = 0
        var firstDeadlock = ""
        for minute in minutes {
            if let description = minute.look {
                stuck += 1
                inARow += 1
                longest = max(longest, inARow)
                if firstDeadlock.isEmpty { firstDeadlock = description }
            } else {
                inARow = 0
            }
        }
        let counts = [ksLine.id, syLine.id, throughLine.id].map { id -> String in
            let l = played.line(id: id)!
            let sent = zip(l.runs, l.runDays).filter { $0.1 != nil }.count
            return "\(l.name): \(sent)/\(l.runs.count)"
        }.joined(separator: ", ")
        let throughState = throughLine.trains.compactMap { id -> String? in
            guard let t = played.train(id: id) else { return nil }
            let at = played.stationsStoppedAt(by: id).compactMap { played.station(id: $0)?.name }.joined(separator: "/")
            return "\(t.name)@\(at) exec=\(String(describing: t.execution)) pos=\(String(describing: t.position))"
        }.joined(separator: " | ")
        // Decision 1115: on the map moved to take in Yamaguchi, the track
        // cells near Kokura moved with it, and the through trains wait on
        // the Sanyo Shinkansen's own a little longer (13:40, as
        // SanyoShinkansenTests sees): at most 4 minutes a day, at most 2 in
        // a row, every run still sent.
        XCTAssertLessThanOrEqual(longest, 2, "minutes in a row with a deadlock; first=\(firstDeadlock)")
        XCTAssertLessThanOrEqual(stuck, 4, "deadlock minutes=\(stuck); first=\(firstDeadlock); counts=\(counts); through=\(throughState)")
        for id in [ksLine.id, syLine.id] {
            let after = try XCTUnwrap(played.line(id: id))
            XCTAssertEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, after.runs.count, "\(after.name): \(counts); firstDeadlock=\(firstDeadlock); through=\(throughState)")
        }
        // Decision 1126: of the through runs, all but three from Kokura (at
        // 11:01, 18:01 and 20:41): a set late into a Kokura loop that the
        // next through train's route was already set into is sent to the
        // depot at Kumamoto (decisions 297, 609), left in the handoff.
        let after = try XCTUnwrap(played.line(id: throughLine.id))
        XCTAssertGreaterThanOrEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, after.runs.count - 3, "\(after.name): \(counts); firstDeadlock=\(firstDeadlock); through=\(throughState)")
    }

    /// Buying the Kyushu Shinkansen alone keeps its single-line behaviour with
    /// no through service created.
    func testBuyingKyushuShinkansenAloneHasNoThroughService() throws {
        let ks = try Self.kyushuAlone()
        for purchase in ks.purchases {
            XCTAssertNil(purchase.problem, "\(purchase.id)")
            XCTAssertTrue(purchase.bought, "\(purchase.id): \(purchase.message)")
        }
        XCTAssertNil(ks.session.world.acquisition(of: ShinkansenThroughRuns.realLineID))
        XCTAssertEqual(ks.session.world.lines.count, 1)
    }

    /// Decision 1279: the Sanyo Shinkansen bought at 07:00, with the Kyushu
    /// Shinkansen's trains already running, still brings the through
    /// service. Before it, the through line's first set at Kagoshima-Chuo
    /// was given a platform a Kyushu train had already set its route into
    /// (it was not standing there yet), the offer failed with the track
    /// reserved, and the Sanyo Shinkansen was laid on its own.
    func testBuyingSanyoShinkansenAtSevenStillBringsTheThroughService() throws {
        let ground = try Self.sharedGround()
        let railways = try FukuokaRailwaysTests.railways()
        let traces = try Self.openBlank().realRailwayTraces
        let buyableKS = try XCTUnwrap(Self.openBlank().realLineBundles.first { $0.lines.contains { $0.id == KyushuShinkansenTests.id } })

        // More than one test is running when Kyushu alone was already built:
        // lay out Sanyo on it and start the 24-hour day alongside this test.
        let overlapsThrough = Self.ksBought != nil && Self.throughState == nil
        if overlapsThrough { try Self.startThroughOfferIfReady(ahead: true) }

        Self.pool.start(.realisticKS, ahead: false) { _ in
            var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000_000), start: 0)
            var options = NewGameOptions()
            options.rules = .realistic
            options.apply(to: &world)
            try world.mapGround()
            world.setSpeed(.normal)
            let laying = RealLineLaying(
                world: world, railways: railways, traces: traces, language: .traditionalChinese,
                population: ground.population, places: nil, water: ground.water, coverage: nil, heights: ground.heights
            )
            return .realisticKS(world: world, offer: laying.offer(for: buyableKS), bundleIDs: buyableKS.lines.map(\.id))
        }

        var waiting: Set<WorkKey> = [.realisticKS]
        if overlapsThrough { waiting.insert(.syOffer) }
        while !Self.pool.isMade(.realisticKS) {
            Self.pool.wait(forAnyOf: waiting)
            if Self.pool.isMade(.syOffer) {
                waiting.remove(.syOffer)
                try Self.launchThroughDayIfOfferReady()
            }
        }
        if Self.pool.isMade(.syOffer) { try Self.launchThroughDayIfOfferReady() }

        guard case .realisticKS(let realisticWorld, let ksOffer, let bundleIDs) = try Self.pool.take(.realisticKS) else {
            XCTFail("expected realistic KS offer")
            return
        }
        let session = try Self.copy(Self.openBlank())
        session.world = realisticWorld
        XCTAssertTrue(Set(bundleIDs).isSubset(of: Set([KyushuShinkansenTests.id])), "\(KyushuShinkansenTests.id) is sold with \(bundleIDs)")
        XCTAssertTrue(
            session.acquireRealLines(ksOffer),
            "\(bundleIDs) not bought: \(ksOffer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")"
        )
        _ = session.kept()
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) in
            while world.clock.now.seconds < 7 * 3_600 { try world.advance(ticks: 1) }
            return ""
        })
        if Self.pool.isMade(.syOffer) { try Self.launchThroughDayIfOfferReady() }
        try TimetableCheckupAllBoughtTests.buyAsSold(["sanyoshinkansen:SY"], in: session)
        _ = session.kept()
        XCTAssertNotNil(session.world.acquisition(of: ShinkansenThroughRuns.realLineID))
    }
}
