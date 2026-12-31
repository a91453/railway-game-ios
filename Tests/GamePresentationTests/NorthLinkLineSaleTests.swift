import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1360: the TRA North-Link Line (Su'aoxin–Hualien, 13 stations,
/// double track) on sale on Taiwan's real-world map, with the Hualien
/// depot, its real timetable, and Su'aoxin shared with the Yilan Line.
@MainActor
final class NorthLinkLineSaleTests: XCTestCase {
    static let id = RealBranchLine.northLinkLine
    static let stops = [
        "蘇澳新", "永樂", "東澳", "南澳", "武塔", "漢本", "和平",
        "和仁", "崇德", "新城 (太魯閣)", "景美", "北埔", "花蓮",
    ]

    /// A new Taiwan game centred on the North-Link Line (near Heping),
    /// tile by tile, with the requested rules.
    static func game(at latitude: Double = 24.30, _ longitude: Double = 121.75, rules: NewGameRules = .realistic) throws -> GameSession {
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
    /// while the purchase and shared-station tests run.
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
        let runs = try XCTUnwrap(railways.branchRuns[RealBranchLine.northLinkNetwork])
        XCTAssertEqual(runs.stops, Self.stops)
        XCTAssertEqual(runs.runs.filter { !$0.positioning }.count, 116)
        XCTAssertEqual(runs.overnight, ["花蓮": 10, "蘇澳新": 5])
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.id).map(\.chinese), ["花蓮機務段"])
        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .cape)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: Self.id), "emu800")
    }

    /// Its name in the three languages, as the sale list shows it.
    func testItsName() throws {
        let session = try Self.roundIt()
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale")
        XCTAssertTrue(line.isDoubleTrack)
        XCTAssertEqual(line.name(in: .english), "North-Link Line")
        XCTAssertEqual(line.name(in: .traditionalChinese), "北迴線")
        XCTAssertEqual(line.name(in: .japanese), "北廻線")
    }

    /// The Hualien depot stands beside the line north of Hualien, off its
    /// track, its yard holding a 14-car train on each siding.
    func testTheHualienDepotSite() throws {
        let site = try XCTUnwrap(RealLineDepotSite.sites(of: Self.id).first)
        XCTAssertEqual(site.english, "Hualien Depot")
        XCTAssertEqual(site.sidingCars, 14)
        XCTAssertTrue((16...20).contains(site.sidings))
        XCTAssertEqual(site.stablesFor, "花蓮")
        XCTAssertEqual(site.name(in: .english), "Hualien Depot")
        XCTAssertEqual(site.name(in: .traditionalChinese), "花蓮機務段")
    }

    /// The North-Link Line is sold by itself, lays its 13 stations and the
    /// Hualien depot, and runs 8-car trains.
    func testTheNorthLinkLineBuysCleanlyOnTheRealMap() throws {
        try Self.startTwoDaysIfNeeded()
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
        XCTAssertEqual(acquisition.trains.count, 15)
        let depots = ([acquisition.depot] + (acquisition.moreDepots ?? [])).compactMap { $0?.name }
        XCTAssertEqual(depots, ["花蓮機務段"])
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        let bought = try XCTUnwrap(session.world.acquisition(of: Self.id)?.line.flatMap { session.world.line(id: $0) })
        XCTAssertEqual(bought.stops.count, 13)
        XCTAssertEqual(bought.assignedTrains.count, 15)
        for trainID in bought.assignedTrains {
            XCTAssertEqual(try XCTUnwrap(session.world.train(id: trainID)).cars, 8)
        }
        // The three overtaking stations have four tracks.
        for name in RealBranchLine.northLinkFourTrackStations {
            let station = try XCTUnwrap(session.world.stations.first { $0.name == name }, name)
            XCTAssertEqual(session.world.network.platforms(of: station.id).count, 4, name)
        }
    }

    /// The Yilan Line and the North-Link Line meet at Su'aoxin; bought in
    /// either order, Su'aoxin is one station at one level, no platform
    /// laid over another.
    func testTheYilanLineAndTheNorthLinkLineShareSuaoxinInEitherOrder() throws {
        for order in [[RealBranchLine.yilanLine, Self.id], [Self.id, RealBranchLine.yilanLine]] {
            let session = try Self.wholeTaiwan()
            defer { _ = session.kept() }
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let laid = SharedStationLayoutTests.platforms(of: session.world, laidBy: laidBy)
            XCTAssertEqual(session.world.stations.filter { $0.name == "蘇澳新" }.count, 1, "\(order): one Su'aoxin")
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: session.world), [], "\(order): no stacked platforms")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: session.world), [], "\(order): Su'aoxin at one level")
            for id in order {
                let line = session.world.acquisition(of: id)?.line.flatMap { session.world.line(id: $0) }
                XCTAssertFalse(line?.assignedTrains.isEmpty ?? true, "\(order): \(id) runs")
            }
        }
    }

    /// Two whole days of the North-Link Line alone under the realistic
    /// rules: no train stands deadlocked for more than ten minutes.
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
    /// North-Link and Yilan Lines first, on the real ground and on flat
    /// ground (decision 1268's every-line check, with this line first).
    /// By hand (`EVERY_LINE=1`): it takes minutes. ci.yml's every-line
    /// jobs buy the same lines in the game's order every night
    /// (`TaiwanEveryLineTests`, `TaiwanEveryLineFlatTests`).
    func testEveryTaiwanLineWithTheNorthLinkLineOnTheRealGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: false, first: [Self.id, RealBranchLine.yilanLine], nightly: true)
    }

    func testEveryTaiwanLineWithTheNorthLinkLineOnFlatGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: true, first: [Self.id, RealBranchLine.yilanLine], nightly: true)
    }

    /// The North-Link Line's timetable file reads as a day's timetable,
    /// every train calling only at the line's stations, Hualien or Su'aoxin
    /// among them.
    func testTheTimetableFileReads() throws {
        let schedule = try RealDailySchedule(data: BundledRealData.file("tra-north-link-schedule", "json"))
        XCTAssertEqual(schedule.date, "20261019")
        XCTAssertEqual(schedule.trains.count, 98)
        let operations = try XCTUnwrap(BundledRealData.railways().operations)
        XCTAssertEqual(operations.schedule(forSystem: "tra-north-link")?.trains.count, 98, "the game reads it")
        let names = Set(Self.stops)
        for train in schedule.trains {
            XCTAssertTrue(train.stops.contains { $0.name == "花蓮" || $0.name == "蘇澳新" }, train.number)
            XCTAssertTrue(train.stops.allSatisfy { names.contains($0.name) }, train.number)
        }
    }
}
