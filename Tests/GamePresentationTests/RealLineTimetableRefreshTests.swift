import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1761: a line bought with an older timetable is offered the
/// latest one from its panel, and a line that runs it is not.
@MainActor
final class RealLineTimetableRefreshTests: XCTestCase {
    static let sanyo = KansaiShinkansenThroughRuns.sanyoRealLine
    static let tokaido = "tokaidoshinkansen:TK"

    /// The save of build 176 (`SaveFixtures/v130-kansai-shinkansen-bought.json`):
    /// the Sanyo and Tokaido Shinkansen bought together on Kansai's whole
    /// map, before decision 1723 moved Shin-Kobe's first train and the
    /// Sanyo Shinkansen's positioning runs; opened with today's railways.
    static func savedIn176() throws -> GameSession {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SaveFixtures/v130-kansai-shinkansen-bought.json")
        let saved = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: url))
        let session = GameSession(world: saved.world, language: .traditionalChinese)
        let ground = try KansaiRailwaysTests.ground()
        session.railways = try KansaiRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    // MARK: - Opened and bought once (decision 2457)

    /// ``savedIn176()`` and ``boughtNow()``, for all the tests here: only
    /// read or copied once made.
    private static var saved: GameSession?, now: GameSession?

    override class func tearDown() {
        MainActor.assumeIsolated {
            saved = nil
            now = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// The save of build 176 for one test to go on from.
    private static func opened176() throws -> GameSession {
        let opened = try saved ?? savedIn176().kept()
        saved = opened
        return opened.copy()
    }

    private static func soldNow() throws -> GameSession {
        let bought = try now ?? boughtNow().kept()
        now = bought
        return bought
    }

    /// The two lines bought now, as a player buys them.
    static func boughtNow() throws -> GameSession {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        try TimetableCheckupAllBoughtTests.buyTogether([sanyo, tokaido], in: session)
        return session
    }

    static func line(_ realLine: String, in session: GameSession) throws -> ServiceLine {
        try XCTUnwrap(session.world.acquisition(of: realLine)?.line.flatMap { session.world.line(id: $0) }, realLine)
    }

    static func counted(_ runs: [LineRun]) -> [LineRun: Int] {
        runs.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    /// The save of build 176 runs the Sanyo Shinkansen's runs of then (246
    /// with the through service's taken out). Its panel offers the latest
    /// timetable, free, and updated it runs what the line bought now runs;
    /// its stations, track, trains and the through service stay as they
    /// were, it is not offered again, and the command log replays it. The
    /// Tokaido Shinkansen and the through service, unchanged since, are
    /// not offered.
    func testTheSanyoShinkansenOfBuild176GetsTheLatestTimetable() throws {
        let session = try Self.opened176()
        let now = try Self.soldNow()
        let sanyo = try Self.line(Self.sanyo, in: session)
        let through = try Self.line(KansaiShinkansenThroughRuns.realLineID, in: session)
        XCTAssertEqual(sanyo.runs.count, 246)
        XCTAssertFalse(session.refreshesRealTimetable(try Self.line(Self.tokaido, in: session).id))
        XCTAssertFalse(session.refreshesRealTimetable(through.id))
        XCTAssertTrue(session.refreshesRealTimetable(sanyo.id))
        for line in now.world.lines { XCTAssertFalse(now.refreshesRealTimetable(line.id), "\(line.name) bought now") }

        session.selectLine(sanyo.id)
        let offer = try XCTUnwrap(session.selectedLineTimetableRefreshOffer)
        XCTAssertNil(offer.problem, offer.problem ?? "")
        XCTAssertFalse(offer.waitsForTheLastTrain)
        XCTAssertEqual(offer.price, .zero)
        XCTAssertEqual(offer.newTrains, 0)
        XCTAssertEqual(offer.unplaced, 0)
        XCTAssertTrue(offer.canRefresh(balance: session.world.economy.balance))
        XCTAssertEqual(offer.confirmTitle(in: .traditionalChinese), "免費更新")
        XCTAssertEqual(RealLineTimetableRefreshOffer.buttonTitle(in: .traditionalChinese), "更新至最新時刻表")
        let refresh = try XCTUnwrap(offer.refresh)

        let balance = session.world.economy.balance
        let edges = session.world.network.edges.count
        let track = session.world.acquisition(of: Self.sanyo)?.track
        XCTAssertTrue(session.refreshRealTimetable(offer), session.message?.text ?? "")
        XCTAssertEqual(session.world.economy.balance, balance)
        let updated = try Self.line(Self.sanyo, in: session)
        XCTAssertEqual(Self.counted(updated.runs), Self.counted(try Self.line(Self.sanyo, in: now).runs))
        XCTAssertEqual(updated.stops, sanyo.stops)
        XCTAssertEqual(updated.trains, sanyo.trains)
        XCTAssertEqual(updated.depots, sanyo.depots)
        XCTAssertEqual(session.world.network.edges.count, edges)
        XCTAssertEqual(session.world.acquisition(of: Self.sanyo)?.track, track)
        XCTAssertEqual(try Self.line(KansaiShinkansenThroughRuns.realLineID, in: session).runs, through.runs)
        XCTAssertFalse(session.refreshesRealTimetable(sanyo.id))
        XCTAssertNil(session.timetableRefreshOffer(for: sanyo.id))
        let encoded = try JSONEncoder().encode(PlayerCommand.refreshRealLineTimetable(refresh))
        XCTAssertEqual(try JSONDecoder().decode(PlayerCommand.self, from: encoded), .refreshRealLineTimetable(refresh))
    }

    /// A Sanyo Shinkansen of build 176 with the Tokaido Shinkansen bought
    /// again today: the through service built anew takes its runs over
    /// from the old timetable, the panel then offers the latest, and
    /// updated, the line runs what the two bought together now run, and
    /// the day's runs are all sent.
    func testAnOldSanyoShinkansenWithTheTokaidoShinkansenBoughtNow() throws {
        let session = try Self.opened176()
        let through = try Self.line(KansaiShinkansenThroughRuns.realLineID, in: session)
        session.selectLine(through.id)
        session.removeSelectedLine()
        XCTAssertNil(session.world.acquisition(of: KansaiShinkansenThroughRuns.realLineID)?.line, session.message?.text ?? "")
        session.selectLine(try Self.line(Self.tokaido, in: session).id)
        session.removeSelectedLine()
        XCTAssertNil(session.world.acquisition(of: Self.tokaido)?.line, session.message?.text ?? "")
        let given = try Self.line(Self.sanyo, in: session)
        XCTAssertEqual(given.runs.count, 282)
        XCTAssertTrue(session.refreshesRealTimetable(given.id))

        let tokaido = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.tokaido }, "sold by itself beside the Sanyo Shinkansen")
        let bought = session.realLineOffer(for: tokaido)
        XCTAssertTrue(session.acquireRealLine(bought), bought.problem ?? session.message?.text ?? "")
        let sanyo = try Self.line(Self.sanyo, in: session)
        XCTAssertEqual(sanyo.runs.count, 246)
        XCTAssertTrue(session.refreshesRealTimetable(sanyo.id))
        let offer = try XCTUnwrap(session.timetableRefreshOffer(for: sanyo.id))
        XCTAssertNil(offer.problem, offer.problem ?? "")
        XCTAssertTrue(session.refreshRealTimetable(offer), session.message?.text ?? "")

        let now = try Self.soldNow()
        XCTAssertEqual(Self.counted(try Self.line(Self.sanyo, in: session).runs), Self.counted(try Self.line(Self.sanyo, in: now).runs))
        XCTAssertFalse(session.refreshesRealTimetable(sanyo.id))
        var world = session.world
        for result in try TimetableCheckup.play(&world, day: 0) {
            XCTAssertEqual(result.notSent, [], "\(result)")
        }
    }

    /// A line whose data has no timetable left, or whose stops are no
    /// longer the real line's, is offered nothing.
    func testNothingIsOfferedWithoutTheRealLine() throws {
        let session = try Self.opened176()
        let sanyo = try Self.line(Self.sanyo, in: session)
        var railways = try XCTUnwrap(session.railways)
        railways.metroRuns[Self.sanyo] = nil
        session.railways = railways
        XCTAssertFalse(session.refreshesRealTimetable(sanyo.id))
        session.railways = nil
        XCTAssertFalse(session.refreshesRealTimetable(sanyo.id))
        XCTAssertNil(session.timetableRefreshOffer(for: sanyo.id))
    }
}
