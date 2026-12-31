import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1363: the TRA Taitung Line (Taitung–Hualien, 27 stations, its
/// eight stretches double and single in turn) on sale on Taiwan's
/// real-world map, with the Taitung depot and the Yuli sidings, its real
/// timetable, and Hualien shared with the North-Link Line.
@MainActor
final class TaitungLineSaleTests: XCTestCase {
    static let id = RealBranchLine.taitungLine
    static let stops = [
        "臺東", "山里", "鹿野", "瑞源", "瑞和", "關山", "海端", "池上", "富里", "東竹", "東里", "玉里", "三民", "瑞穗",
        "富源", "大富", "光復", "萬榮", "鳳林", "南平", "林榮新光", "豐田", "壽豐", "平和", "志學", "吉安", "花蓮",
    ]

    /// The tracks each station is laid with (`tra_branch_runs.json`): the
    /// ends as many as stand there at once, Yuli four, every other station
    /// of a double stretch its two main tracks, and every station of a
    /// single stretch its real passing tracks: Ruihe, Dafu and Pinghe one,
    /// where two trains cannot pass.
    static let tracks: [String: Int] = [
        "臺東": 4, "山里": 2, "鹿野": 2, "瑞源": 3, "瑞和": 1, "關山": 4, "海端": 2, "池上": 2, "富里": 3, "東竹": 2,
        "東里": 2, "玉里": 4, "三民": 2, "瑞穗": 2, "富源": 4, "大富": 1, "光復": 2, "萬榮": 2, "鳳林": 2, "南平": 2,
        "林榮新光": 2, "豐田": 2, "壽豐": 2, "平和": 1, "志學": 2, "吉安": 2, "花蓮": 7,
    ]

    /// A new Taiwan game centred on the Taitung Line (near Yuli), tile by
    /// tile, with the requested rules.
    static func game(at latitude: Double = 23.39, _ longitude: Double = 121.33, rules: NewGameRules = .realistic) throws -> GameSession {
        try YilanLineSaleTests.game(at: latitude, longitude, rules: rules)
    }

    // MARK: - Read-only shared openings and background two-day run (decision 2476)

    private struct TwoDaysOutcome: Sendable {
        let completed: Bool
        let clockSeconds: Int64
        let worstMinutes: Int64
        let worstTrain: String
        let worstAt: Int64
    }

    private final class TwoDaysRun: @unchecked Sendable {
        private let state = NSCondition()
        private var outcome: TwoDaysOutcome?, failure: (any Error)?, ended = false, unwanted = false

        init(_ world: GameWorld, until end: Int64) {
            let thread = Thread { [self] in
                var world = world
                do {
                    var since: [TrainID: Int64] = [:]
                    var worst: (minutes: Int64, train: String, at: Int64) = (0, "", 0)
                    while world.clock.now.seconds < end, !state.withLock({ unwanted }) {
                        try world.advance(ticks: 1)
                        let now = world.clock.now.seconds
                        let stuck = Set(world.deadlockedTrains())
                        since = since.filter { stuck.contains($0.key) }
                        for train in stuck {
                            let from = since[train] ?? now
                            since[train] = from
                            let minutes = (now - from) / 60
                            if minutes > worst.minutes { worst = (minutes, world.train(id: train)?.name ?? "", now) }
                        }
                    }
                    let done = TwoDaysOutcome(
                        completed: world.clock.now.seconds >= end,
                        clockSeconds: world.clock.now.seconds,
                        worstMinutes: worst.minutes,
                        worstTrain: worst.train,
                        worstAt: worst.at
                    )
                    state.withLock { outcome = done; ended = true; state.broadcast() }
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

        func take() throws -> TwoDaysOutcome {
            try state.withLock {
                while !ended { state.wait() }
                if let failure { throw failure }
                defer { outcome = nil }
                return outcome!
            }
        }

        func callOff() {
            state.withLock {
                unwanted = true
                while !ended { state.wait() }
                outcome = nil
                failure = nil
            }
        }
    }

    /// The game round the line and the whole of Taiwan, nothing bought: only
    /// copied once opened; and the two-day run played on a 16 MiB stack thread
    /// while the shared-station and purchase tests run.
    private static var round: GameSession?, whole: GameSession?
    private static var days: TwoDaysRun?
    private static var twoDaysConsumed = false

    override class func tearDown() {
        MainActor.assumeIsolated {
            days?.callOff()
            days = nil
            twoDaysConsumed = false
            round = nil
            whole = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func roundIt() throws -> GameSession {
        let opened = try round ?? game().kept()
        round = opened
        return opened.copy()
    }

    private static func wholeTaiwan() throws -> GameSession {
        let opened = try whole ?? TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        whole = opened
        return opened.copy()
    }

    private static func startTwoDaysIfNeeded() throws {
        guard days == nil, !twoDaysConsumed else { return }
        var world = try TimetableCheckupWorlds.taiwan(id, rules: .realistic)
        world.setSpeed(.normal)
        days = TwoDaysRun(world, until: 2 * GameTime.secondsPerDay)
    }

    private static func finishTwoDays() {
        days?.callOff()
        days = nil
        twoDaysConsumed = true
    }

    func testTheRunsAreTheRealDay() throws {
        let railways = try BundledRealData.railways()
        let runs = try XCTUnwrap(railways.branchRuns[RealBranchLine.taitungNetwork])
        XCTAssertEqual(runs.stops, Self.stops)
        XCTAssertEqual(runs.stops.count, 27)
        XCTAssertEqual(runs.runs.filter { !$0.positioning }.count, 79)
        XCTAssertEqual(runs.overnight, ["臺東": 9, "玉里": 3, "花蓮": 4])
        XCTAssertEqual(runs.tracks, Self.tracks)
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.id).map(\.chinese), ["臺東機務分段", "玉里留置線"])
        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .cape)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: Self.id), "emu800")
    }

    /// Its name in the three languages, as the sale list shows it.
    func testItsName() throws {
        let session = try Self.roundIt()
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale")
        XCTAssertFalse(line.isDoubleTrack, "double and single by stretches")
        XCTAssertTrue(line.isTaitungLine)
        XCTAssertEqual(line.name(in: .english), "Taitung Line")
        XCTAssertEqual(line.name(in: .traditionalChinese), "臺東線")
        XCTAssertEqual(line.name(in: .japanese), "台東線")
    }

    // MARK: - The depots

    /// The real main line by the two depots (OpenStreetMap, ODbL): north
    /// of Taitung station to the Shanli tunnel's portal (way 857555699),
    /// and south of Yuli station from the Kecheng bridge (ways 646361645,
    /// 549826730).
    static let taitungLine: [(Double, Double)] = [
        (22.793499, 121.122365), (22.79637, 121.12275), (22.7978, 121.12295), (22.79877, 121.12305), (22.80018, 121.1232),
        (22.80421, 121.12366), (22.80528, 121.12364), (22.80667, 121.12341), (22.809337, 121.122803),
    ]
    static let yuliLine: [(Double, Double)] = [
        (23.322048, 121.310496), (23.32292, 121.31051), (23.32355, 121.31054), (23.32454, 121.3106), (23.32603, 121.31082),
        (23.32727, 121.31097), (23.32825, 121.31109), (23.3288, 121.31117), (23.32991, 121.31124), (23.33119, 121.31139),
    ]

    /// Metres between two points this near each other, on the plane at
    /// their latitude.
    static func metres(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let y = (a.0 - b.0) * 110_900, x = (a.1 - b.1) * 111_320 * cos((a.0 + b.0) / 2 * .pi / 180)
        return (x * x + y * y).squareRoot()
    }

    /// How far `point` is from the polyline `line`, in metres.
    static func metres(_ point: (Double, Double), from line: [(Double, Double)]) -> Double {
        let scale = 111_320 * cos(point.0 * .pi / 180)
        func local(_ p: (Double, Double)) -> (Double, Double) { ((p.1 - point.1) * scale, (p.0 - point.0) * 110_900) }
        return zip(line, line.dropFirst()).map { a, b -> Double in
            let (ax, ay) = local(a), (bx, by) = local(b)
            let dx = bx - ax, dy = by - ay
            let t = max(0, min(1, -(ax * dx + ay * dy) / (dx * dx + dy * dy)))
            let x = ax + t * dx, y = ay + t * dy
            return (x * x + y * y).squareRoot()
        }.min() ?? .infinity
    }

    /// The Taitung depot and the Yuli sidings: their leads leave the line
    /// on it, on a double stretch clear of the stations' loops and the
    /// cuts, and their yards lie beside it, never over its track.
    func testTheDepotSites() throws {
        let sites = RealLineDepotSite.sites(of: Self.id)
        let taitung = try XCTUnwrap(sites.first { $0.chinese == "臺東機務分段" })
        XCTAssertEqual(taitung.english, "Taitung Depot")
        XCTAssertTrue((12...16).contains(taitung.sidings))
        XCTAssertEqual(taitung.stablesFor, "臺東")
        XCTAssertNil(taitung.beyond)
        XCTAssertTrue(taitung.mayLeaveTheFirstTrack, "east of the line, its first track's side going up it")
        XCTAssertEqual(taitung.name(in: .english), "Taitung Depot")
        XCTAssertEqual(taitung.name(in: .traditionalChinese), "臺東機務分段")
        XCTAssertEqual(taitung.name(in: .japanese), "台東機務分段")

        let yuli = try XCTUnwrap(sites.first { $0.chinese == "玉里留置線" })
        XCTAssertEqual(yuli.english, "Yuli Sidings")
        XCTAssertTrue((3...4).contains(yuli.sidings))
        XCTAssertNil(yuli.stablesFor, "Yuli's own overnight sets, a station between the ends")
        XCTAssertNil(yuli.beyond)
        XCTAssertEqual(yuli.name(in: .english), "Yuli Sidings")
        XCTAssertEqual(yuli.name(in: .traditionalChinese), "玉里留置線")
        XCTAssertEqual(yuli.name(in: .japanese), "玉里留置線")

        // Each holds the sets that stand there overnight.
        let overnight = try XCTUnwrap(BundledRealData.railways().branchRuns[RealBranchLine.taitungNetwork]).overnight
        XCTAssertGreaterThanOrEqual(taitung.sidings, try XCTUnwrap(overnight["臺東"]))
        XCTAssertGreaterThanOrEqual(yuli.sidings, try XCTUnwrap(overnight["玉里"]))

        for (site, line) in [(taitung, Self.taitungLine), (yuli, Self.yuliLine)] {
            let junction = (site.junction.latitude, site.junction.longitude)
            XCTAssertLessThan(Self.metres(junction, from: line), 15, "\(site.english): the leads leave the line on it")
            for end in [site.yard.start, site.yard.end] {
                XCTAssertGreaterThan(Self.metres((end.latitude, end.longitude), from: line), 100, "\(site.english): the yard clear of the line")
            }
        }
        // Taitung's: past the station's loops and the second track's ramp
        // (the station's stretch reaches some 240 m, its turnouts 130 m
        // more, the wye's crossover 130 m short of the junction), and its
        // crossovers' far end short of the Shanli tunnel's portal.
        let station = (22.7934597, 121.1224316), portal = (22.809337, 121.122803)
        XCTAssertGreaterThan(Self.metres((taitung.junction.latitude, taitung.junction.longitude), station), 600)
        XCTAssertGreaterThan(Self.metres((taitung.junction.latitude, taitung.junction.longitude), portal), 600)
        // Yuli's: south of the station on the double stretch from Dongli,
        // clear of Yuli's loops and its turn-back crossover there (some
        // 380 m), with the wye's crossovers (270 m past the junction)
        // short of them, and north of the Kecheng bridge.
        let yuliStation = (23.3315585, 121.3115556), bridge = (23.322048, 121.310496)
        XCTAssertLessThan(yuli.junction.latitude, yuliStation.0, "south of Yuli, on the double stretch")
        XCTAssertGreaterThan(Self.metres((yuli.junction.latitude, yuli.junction.longitude), yuliStation), 380 + 270)
        XCTAssertGreaterThan(Self.metres((yuli.junction.latitude, yuli.junction.longitude), bridge), 130 + 100)
    }

    // MARK: - Bought

    /// The Taitung Line is sold by itself, lays its 27 stations with four
    /// stretches of second track (each from and to the first), each
    /// station its tracks, both depots, and runs 8-car trains.
    func testTheTaitungLineBuysCleanlyOnTheRealMap() throws {
        let session = try Self.roundIt()
        defer { _ = session.kept() }
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.map(\.id) == [Self.id] }, "sold by itself")
        let real = try XCTUnwrap(listing.bundle.lines.first)
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem, offer.problem ?? "")
        let acquisition = try XCTUnwrap(offer.acquisition)
        XCTAssertEqual(acquisition.stops.map(\.name), Self.stops)
        XCTAssertEqual(acquisition.cars, 8)
        XCTAssertEqual(acquisition.trains.count, 16)
        let depots = ([acquisition.depot] + (acquisition.moreDepots ?? [])).compactMap { $0?.name }
        XCTAssertEqual(Set(depots), ["臺東機務分段", "玉里留置線"])

        // The second track: pieces 1 to 4, one for each run of double
        // legs, each leaving the first track and coming back onto it, in
        // the line's order, Taitung's to Shoufeng's.
        XCTAssertGreaterThan(acquisition.pieces.count, 5)
        let stretches = acquisition.pieces[1...4]
        for (number, piece) in zip(1..., stretches) {
            XCTAssertEqual(piece.start?.piece, 0, "stretch \(number) leaves the first track")
            XCTAssertEqual(piece.end?.piece, 0, "stretch \(number) comes back onto it")
        }
        let spans = try stretches.map { piece -> ClosedRange<Double> in
            let first: Double = try XCTUnwrap(piece.distances.first)
            let last: Double = try XCTUnwrap(piece.distances.last)
            return first...last
        }
        for (before, after) in zip(spans, spans.dropFirst()) {
            XCTAssertLessThan(before.upperBound, after.lowerBound, "one after the other along the line, the first track alone between")
        }
        let lengths = spans.map { ($0.upperBound - $0.lowerBound) / RealLineAcquisition.metre }
        XCTAssertTrue(lengths.allSatisfy { $0 > 3_000 }, "\(lengths)")
        // Some 50 km of two tracks in all (Guangfu to Shoufeng the longest,
        // 27 km), as the real line has.
        XCTAssertEqual(lengths.reduce(0, +), 50_000, accuracy: 8_000, "\(lengths)")
        XCTAssertEqual(lengths.firstIndex(of: try XCTUnwrap(lengths.max())), 3)

        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        let world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: Self.id)?.line.flatMap { world.line(id: $0) })
        XCTAssertEqual(bought.stops.count, 27)
        XCTAssertEqual(bought.assignedTrains.count, 16)
        for trainID in bought.assignedTrains {
            XCTAssertEqual(try XCTUnwrap(world.train(id: trainID)).cars, 8)
        }
        // Each station its tracks: one at Ruihe, Dafu and Pinghe (single
        // stretches, no passing), the second track's at every station of a
        // double stretch, Yuli four.
        for stationID in bought.stops {
            let station = try XCTUnwrap(world.station(id: stationID))
            let expected = try XCTUnwrap(Self.tracks[station.name], station.name)
            XCTAssertEqual(world.network.platforms(of: stationID).count, expected, station.name)
        }
    }

    /// The North-Link Line and the Taitung Line meet at Hualien, the end
    /// of both; bought in either order, Hualien is one station at one
    /// level, no platform laid over another, and both run.
    func testTheNorthLinkLineAndTheTaitungLineShareHualienInEitherOrder() throws {
        try Self.startTwoDaysIfNeeded()
        for order in [[RealBranchLine.northLinkLine, Self.id], [Self.id, RealBranchLine.northLinkLine]] {
            let session = try Self.wholeTaiwan()
            defer { _ = session.kept() }
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let laid = SharedStationLayoutTests.platforms(of: session.world, laidBy: laidBy)
            XCTAssertEqual(session.world.stations.filter { $0.name == "花蓮" }.count, 1, "\(order): one Hualien")
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: session.world), [], "\(order): no stacked platforms")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: session.world), [], "\(order): Hualien at one level")
            for id in order {
                let line = session.world.acquisition(of: id)?.line.flatMap { session.world.line(id: $0) }
                XCTAssertFalse(line?.assignedTrains.isEmpty ?? true, "\(order): \(id) runs")
            }
        }
    }

    /// Two whole days (48 hours) of the Taitung Line alone under the
    /// realistic rules: no train stands deadlocked for more than ten
    /// minutes, the single stretches' meets included.
    func testTwoDaysWithoutADeadlock() throws {
        try Self.startTwoDaysIfNeeded()
        let played = try XCTUnwrap(Self.days)
        defer { Self.finishTwoDays() }
        let outcome = try played.take()
        XCTAssertTrue(outcome.completed, "two-day run cancelled early")
        XCTAssertGreaterThanOrEqual(outcome.clockSeconds, 2 * GameTime.secondsPerDay)
        XCTAssertLessThanOrEqual(
            outcome.worstMinutes, 10,
            "\(outcome.worstTrain) deadlocked \(outcome.worstMinutes) min, until day \(outcome.worstAt / GameTime.secondsPerDay) \(outcome.worstAt % GameTime.secondsPerDay / 3_600):\(outcome.worstAt % 3_600 / 60)"
        )
    }

    /// Every line on sale on the whole of Taiwan bought in one world, the
    /// Taitung and North-Link Lines first, on the real ground and on flat
    /// ground (decision 1268's every-line check, with this line first).
    /// By hand (`EVERY_LINE=1`): it takes minutes. ci.yml's every-line
    /// jobs buy the same lines in the game's order every night
    /// (`TaiwanEveryLineTests`, `TaiwanEveryLineFlatTests`).
    func testEveryTaiwanLineWithTheTaitungLineOnTheRealGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: false, first: [Self.id, RealBranchLine.northLinkLine], nightly: true)
    }

    func testEveryTaiwanLineWithTheTaitungLineOnFlatGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: true, first: [Self.id, RealBranchLine.northLinkLine], nightly: true)
    }

    /// The Taitung Line's timetable file reads as a day's timetable, every
    /// train calling only at the line's stations.
    func testTheTimetableFileReads() throws {
        let schedule = try RealDailySchedule(data: BundledRealData.file("tra-taitung-schedule", "json"))
        XCTAssertEqual(schedule.date, "20261019")
        XCTAssertEqual(schedule.trains.count, 69)
        let operations = try XCTUnwrap(BundledRealData.railways().operations)
        XCTAssertEqual(operations.schedule(forSystem: "tra-taitung")?.trains.count, 69, "the game reads it")
        let names = Set(Self.stops)
        for train in schedule.trains {
            XCTAssertTrue(train.stops.allSatisfy { names.contains($0.name) }, train.number)
        }
    }
}
