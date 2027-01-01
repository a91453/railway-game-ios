import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1147 (NIPPO-LINE): JR Kyushu's Nippo Line from Kokura to Oita
/// and on to Miyazaki Airport, in the Relay Kamome's system (`jrkyushu`):
/// two lines, Kokura to Oita on two tracks (`NP`) and Oita to Miyazaki
/// Airport on one, a loop at each station (`NS`), sold together (they share
/// Oita), run to JR Kyushu's timetable of its limited expresses. The Hohi
/// Line, which meets them at Oita, is still sold by itself. Their day's
/// lateness is the checkup's (`TimetableCheckupAllBoughtTests.testNippoLine`).
@MainActor
final class NippoLineTests: XCTestCase {
    static let north = "jrkyushu:NP", south = "jrkyushu:NS"
    static let northStops = ["小倉", "下曾根", "朽網", "行橋", "宇島", "中津", "柳之浦", "宇佐", "杵築", "龜川", "別府", "大分"]
    static let southStops = ["大分", "鶴崎", "大在", "幸崎", "佐志生", "熊崎", "臼杵", "津久見", "淺海井", "海崎", "佐伯",
                             "直見", "直川", "重岡", "市棚", "延岡", "南延岡", "土土呂", "門川", "日向市", "東都農", "都農",
                             "川南", "高鍋", "佐土原", "日向住吉", "宮崎神宮", "宮崎", "南宮崎", "宮崎機場"]
    /// The loops south of Oita where one limited express waits for one the
    /// other way, which no train calls at otherwise.
    static let loops: Set = ["佐志生", "熊崎", "淺海井", "海崎", "直見", "直川", "重岡", "市棚", "土土呂", "東都農", "川南", "日向住吉"]
    /// Its stations (Oita once), for the system's other lines' tests.
    static var stops: [String] { northStops + southStops.dropFirst() }
    /// A new game begun round Oita (`pack.json`'s starts).
    static let oita = 6

    // MARK: - Shared Oita base, parallel purchase chains, and overlapped day run (decision 2532)

    private struct Purchase {
        let id: String
        let problem: String?
        let bought: Bool
        let message: String
    }

    private struct MadeOrder {
        let session: GameSession
        let laidBy: [TrackPlatform: String]
        let purchases: [Purchase]
    }

    private struct DaySetup {
        let listingIsBuyable: Bool?
        let cars: [Int]
        let acquired: Bool
        let errorMessage: String
        let world: GameWorld
        let day: PlayedApart<Bool>
    }

    private enum WorkKey: Hashable, Sendable {
        case single([String])
        case bundle
    }

    private enum WorkValue: Sendable {
        case single(RealLineOffer)
        case bundle(RealLineBundleOffer)
    }

    private static let oitaOrders: [[String]] = [
        [HohiLineTests.id, north, south],
        [north, south, HohiLineTests.id],
    ]

    @MainActor
    private final class Games {
        private let blank: GameSession
        private var made: [[String]: Result<MadeOrder, any Error>] = [:]
        private var underWay: Set<WorkKey> = []
        private var wanted: [[String]: Bool] = [:]
        private var dayResult: Result<DaySetup, any Error>?
        private let pool = TestBuildPool<WorkKey, WorkValue>()

        init() throws {
            blank = try FukuokaRailwaysTests.fukuoka(start: NippoLineTests.oita, balance: RelayKamomeTests.everyLine).kept()
            _ = blank.realRailwayTraces
            made[[]] = .success(MadeOrder(session: blank, laidBy: [:], purchases: []))
        }

        private func copy(_ session: GameSession) -> GameSession {
            let copy = blank.copy()
            copy.world = session.world
            copy.buyableRealLinesMemo = session.buyableRealLinesMemo
            return copy.kept()
        }

        func prepareOitaOrders(prewarmDay: Bool) throws -> [MadeOrder] {
            for order in oitaOrders { want(order, ahead: false) }
            if prewarmDay { startBundleOffer(ahead: true) }
            buyWhatIsLaidOut()
            while oitaOrders.contains(where: { made[$0] == nil }) {
                pool.wait(forAnyOf: underWay)
                buyWhatIsLaidOut()
            }
            let results = try oitaOrders.map { try made[$0]!.get() }
            made = made.filter { $0.key.isEmpty }
            return results
        }

        func prepareDay(prewarmOita: Bool) throws -> DaySetup {
            startBundleOffer(ahead: false)
            if prewarmOita {
                for order in oitaOrders { want(order, ahead: true) }
            }
            buyWhatIsLaidOut()
            while dayResult == nil {
                pool.wait(forAnyOf: underWay)
                buyWhatIsLaidOut()
            }
            return try dayResult!.get()
        }

        private func startBundleOffer(ahead: Bool) {
            guard dayResult == nil, !underWay.contains(.bundle) else { return }
            do {
                let ids = [NippoLineTests.north, NippoLineTests.south]
                let bundle = try XCTUnwrap(blank.realLineBundles.first { $0.lines.map(\.id) == ids }, "\(ids) sold together")
                let laying = blank.realLineLaying
                underWay.insert(.bundle)
                pool.start(.bundle, ahead: ahead) { _ in .bundle(laying.offer(for: bundle)) }
            } catch {
                dayResult = .failure(error)
            }
        }

        private func want(_ order: [String], ahead: Bool) {
            guard made[order] == nil, !order.isEmpty else { return }
            want(Array(order.dropLast()), ahead: ahead)
            wanted[order] = ahead && wanted[order] != false
            layOut(order)
        }

        private func layOut(_ order: [String]) {
            let beforeKey = Array(order.dropLast())
            guard let ahead = wanted[order], let before = made[beforeKey], let id = order.last else { return }
            let key = WorkKey.single(order)
            guard !underWay.contains(key) else { return }
            do {
                let session = try before.get().session
                let laying = session.realLineLaying
                let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(order): \(id) on sale")
                underWay.insert(key)
                pool.start(key, ahead: ahead) { _ in .single(laying.offer(for: real)) }
            } catch {
                made[order] = .failure(error)
                wanted[order] = nil
            }
        }

        private func buyWhatIsLaidOut() {
            for key in Array(underWay) where pool.isMade(key) {
                underWay.remove(key)
                switch key {
                case .bundle:
                    dayResult = Result {
                        guard case .bundle(let offer) = try pool.take(key) else {
                            throw TestBuildPool<WorkKey, WorkValue>.NeverStarted(key: key)
                        }
                        let session = copy(blank)
                        let listing = session.realLineListings.first { $0.bundle.lines.map(\.id) == [NippoLineTests.north, NippoLineTests.south] }
                        let reals = [NippoLineTests.north, NippoLineTests.south].compactMap { id in session.buyableRealLines.first { $0.id == id } }
                        let acquired = session.acquireRealLines(offer)
                        let errorMessage = offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? ""
                        _ = session.kept()
                        let world = session.world
                        let start = world.clock.now.seconds
                        let day = PlayedApart<Bool>(world, until: start + 24 * 3_600) { played, _ in
                            !played.deadlockedTrains().isEmpty
                        }
                        return DaySetup(
                            listingIsBuyable: listing?.isBuyable,
                            cars: reals.map(\.cars),
                            acquired: acquired,
                            errorMessage: errorMessage,
                            world: world,
                            day: day
                        )
                    }
                case .single(let order):
                    wanted[order] = nil
                    let beforeKey = Array(order.dropLast())
                    made[order] = Result {
                        let before = try made[beforeKey]!.get()
                        let session = copy(before.session)
                        guard case .single(let offer) = try pool.take(key) else {
                            throw TestBuildPool<WorkKey, WorkValue>.NeverStarted(key: key)
                        }
                        let bought = session.acquireRealLine(offer)
                        let id = order.last!
                        var laidBy = before.laidBy
                        for platform in session.world.network.platforms where laidBy[platform] == nil {
                            laidBy[platform] = id
                        }
                        let purchase = Purchase(id: id, problem: offer.problem, bought: bought, message: session.message?.text ?? "")
                        return MadeOrder(session: session.kept(), laidBy: laidBy, purchases: before.purchases + [purchase])
                    }
                }
            }
            for order in Array(wanted.keys) where !underWay.contains(.single(order)) { layOut(order) }
        }

        func end() {
            if case .success(let setup)? = dayResult {
                setup.day.callOff()
            }
            pool.end()
            dayResult = nil
            made = [:]
            underWay = []
            wanted = [:]
        }
    }

    private static var testsRun = 0
    private static var opened: Games?

    private static func games() throws -> Games {
        if let opened { return opened }
        let made = try Games()
        opened = made
        return made
    }

    override func setUp() async throws {
        Self.testsRun += 1
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            opened?.end()
            opened = nil
            testsRun = 0
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// The two lines' stations with their English and Japanese names, on
    /// 1,067 mm track; the Sonic, Nichirin and Hyuga at the timetable's
    /// times, every train passing the loops but where it waits there for
    /// one the other way.
    func testThePackHasTheLine() throws {
        XCTAssertEqual(FukuokaRailwaysTests.open.issues, [])
        let railways = try FukuokaRailwaysTests.railways()
        for key in ["jrkyushu|NP", "jrkyushu|NS"] {
            let lines = railways.lines.filter { $0.lineKey == key }
            XCTAssertFalse(lines.isEmpty, key)
            XCTAssertTrue(lines.allSatisfy { $0.system.id == "jrkyushu" }, key)
        }
        let stations = railways.stations.filter { $0.system.id == "jrkyushu" && Self.stops.contains($0.chinese) }
        XCTAssertEqual(Set(stations.map(\.chinese)), Set(Self.stops))
        func station(_ chinese: String) -> RealRailways.Station? { stations.first { $0.chinese == chinese } }
        XCTAssertEqual(station("柳之浦")?.english, "Yanagigaura")
        XCTAssertEqual(station("柳之浦")?.japanese, "柳ケ浦")
        XCTAssertEqual(station("宮崎機場")?.english, "Miyazaki Airport")
        XCTAssertEqual(station("宮崎機場")?.japanese, "宮崎空港")
        XCTAssertEqual(station("日向市")?.english, "Hyugashi")

        let north = try XCTUnwrap(railways.metroRuns[Self.north])
        XCTAssertEqual(north.stops, Self.northStops)
        let northReal = north.runs.filter { !$0.positioning }
        XCTAssertEqual(northReal.count, 68)
        // The Sonic 1 leaves Kokura at 7:14 and reaches Oita at 8:44 (the
        // 2026-03-14 timetable).
        let sonic = try XCTUnwrap(northReal.first { $0.calls.first?.station == "小倉" && $0.calls.first?.departure == 7 * 3600 + 14 * 60 })
        XCTAssertEqual(sonic.calls.last?.station, "大分")
        XCTAssertEqual(sonic.calls.last?.arrival, 8 * 3600 + 44 * 60)

        let south = try XCTUnwrap(railways.metroRuns[Self.south])
        XCTAssertEqual(south.stops, Self.southStops)
        let southReal = south.runs.filter { !$0.positioning }
        XCTAssertEqual(southReal.count, 35)
        // The Nichirin 1 leaves Oita at 7:01 and reaches Miyazaki Airport
        // at 10:52.
        let nichirin = try XCTUnwrap(southReal.first { $0.calls.first?.station == "大分" && $0.calls.first?.departure == 7 * 3600 + 1 * 60 })
        XCTAssertEqual(nichirin.calls.last?.station, "宮崎機場")
        XCTAssertEqual(nichirin.calls.last?.arrival, 10 * 3600 + 52 * 60)
        // A loop is called at only by a train that waits there for one the
        // other way; each loop has one at least.
        let waits = southReal.flatMap { run in run.calls.map(\.station).filter { Self.loops.contains($0) && !run.passes.contains($0) } }
        XCTAssertEqual(Set(waits), Self.loops)
        XCTAssertEqual(waits.count, 56)

        XCTAssertEqual(TrackGauge.ofRealLine(Self.north), .cape)
        XCTAssertFalse(RealBranchLine.singleTrackUrban.contains(Self.north), "two tracks north of Oita")
        XCTAssertTrue(RealBranchLine.singleTrackUrban.contains(Self.south), "one south of it")
        let bundles = try FukuokaRailwaysTests.fukuoka().kept().realLineListings.map { $0.bundle.lines.map(\.id) }
            .filter { $0.contains(Self.north) || $0.contains(Self.south) || $0.contains(HohiLineTests.id) }
        XCTAssertEqual(bundles, [[Self.north, Self.south], [HohiLineTests.id]], "the Nippo Line together, the Hohi Line by itself")
    }

    /// Bought together from a new game begun round Oita: six-car sets north
    /// of Oita and four-car ones south of it on 1,067 mm track, one Oita,
    /// and a whole day with every train sent and none in a deadlock.
    func testTheLineIsBoughtAndRunsItsDay() throws {
        let setup = try Self.games().prepareDay(prewarmOita: Self.testsRun > 1)
        let isBuyable = try XCTUnwrap(setup.listingIsBuyable)
        XCTAssertTrue(isBuyable)
        XCTAssertEqual(setup.cars, [6, 4])
        XCTAssertTrue(setup.acquired, "\([Self.north, Self.south]) not bought: \(setup.errorMessage)")

        let world = setup.world
        XCTAssertEqual(world.stations.filter { $0.name == "大分" }.count, 1, "one Oita")
        var lines: [ServiceLine] = []
        for (id, stops, runs, cars) in [(Self.north, Self.northStops, 68, 6), (Self.south, Self.southStops, 37, 4)] {
            let bought = try XCTUnwrap(world.acquisition(of: id))
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
            XCTAssertFalse(line.isHighSpeed, id)
            XCTAssertEqual(Set(line.stops.compactMap { world.station(id: $0)?.name }), Set(stops), id)
            XCTAssertEqual(line.runs.count, runs, id)
            for train in line.trains {
                XCTAssertEqual(try XCTUnwrap(world.train(id: train)).cars, cars, id)
            }
            let track = Set(try XCTUnwrap(bought.track))
            XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.cape], id)
            lines.append(line)
        }

        let (minutes, played) = try setup.day.all()
        XCTAssertEqual(minutes.count, 24 * 60)
        let stuck = minutes.filter(\.look).count
        // The fifth Hyuga to stand at Nobeoka for the night, at 23:58,
        // finds the four loops its leg names taken, and the dispatcher lets
        // it in to a main platform after a minute (decision 740).
        XCTAssertEqual(stuck, 1, "minutes of the day with a deadlock")
        for line in lines {
            let after = try XCTUnwrap(played.line(id: line.id))
            // Every run of the day sent but, south of Oita, the set that
            // runs empty from Nobeoka at 2:05, the next day.
            let unsent = zip(after.runs, after.runDays).filter { $0.1 == nil }.map(\.0)
            XCTAssertEqual(unsent.map { $0.times.first?.departure ?? 0 }, line.id == lines.first?.id ? [] : [26 * 3600 + 5 * 60 + 35],
                           "every run of the day sent")
        }
    }

    /// Oita, the Hohi Line's end and the Nippo Line's middle, bought in
    /// either order: one station, both lines' platforms at one height side
    /// by side, none over another (real-line-laying §2).
    func testOitaIsOneStationEitherWay() throws {
        let built = try Self.games().prepareOitaOrders(prewarmDay: Self.testsRun > 1)
        for (order, item) in zip(Self.oitaOrders, built) {
            for purchase in item.purchases {
                XCTAssertNil(purchase.problem, "\(order): \(purchase.id)")
                XCTAssertTrue(purchase.bought, "\(order): \(purchase.id): \(purchase.message)")
            }
            let laidBy = item.laidBy
            let world = item.session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: world), [], "\(order)")
            let stations = world.stations.filter { $0.name == "大分" }
            XCTAssertEqual(stations.count, 1, "\(order): one Oita")
            let oita = try XCTUnwrap(stations.first?.id)
            for id in order {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                XCTAssertTrue(line.stops.contains(oita), "\(order): \(id) stops at Oita")
            }
        }
    }

    /// A game on the map laid before decision 1115, whose east edge is at
    /// 131.33° E, does not hold Usa, Oita or anything south: the lines are
    /// not offered there.
    func testAnOldMapIsNotOfferedTheLine() throws {
        let session = try KyushuShinkansenOldMapTests.oldFukuoka().kept()
        let listing = session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.north } }
        XCTAssertFalse(listing?.isBuyable ?? false)
    }
}
