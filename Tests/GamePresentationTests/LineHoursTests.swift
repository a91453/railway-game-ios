import GameCore
import GamePresentation
import XCTest

/// Decision 1150: a built line's first and last train, moved in the lines
/// panel ten minutes at a time by the new line card's rules, through
/// GameCore's ``GameWorld/setLineServiceWindow(_:to:)``; a line with a real
/// timetable shows its timetable's instead.
final class LineHoursTests: XCTestCase {
    private static let line = TestLine(tiles: 9, row: 1)
    private static let main = LineID(rawValue: 1)
    private static let stations = (1...4).map { StationID(rawValue: $0) }

    private static func makeLineWorld() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 9_216, height: 2_048), economy: GameEconomy(balance: 1_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 480), speed: .normal)
        )
        try Self.line.build(in: &world)
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5), ("Delta", 7)] {
            try Self.line.buildStation(named: name, beside: x, at: 0, in: &world)
        }
        try world.createLine(named: "Main", stops: Self.stations)
        return world
    }

    // MARK: - The rules

    /// The card's rules: the first train stays in the day and an hour
    /// before the last; the last an hour after the first and no later than
    /// 06:00 the next morning. All day is left alone.
    func testTheHoursMoveByTheCardsRules() {
        let standard = ServiceWindow.standard
        XCTAssertEqual(standard.movingOpen(by: -10), .hours(open: 350, close: 1440))
        XCTAssertEqual(standard.movingOpen(by: 10), .hours(open: 370, close: 1440))
        XCTAssertEqual(standard.movingClose(by: 30), .hours(open: 360, close: 1470))
        XCTAssertEqual(standard.movingClose(by: -60), .hours(open: 360, close: 1380))
        // Kept in the day.
        XCTAssertEqual(ServiceWindow.hours(open: 5, close: 1440).movingOpen(by: -10), .hours(open: 0, close: 1440))
        XCTAssertEqual(ServiceWindow.hours(open: 0, close: 1440).movingOpen(by: -10), .hours(open: 0, close: 1440))
        // An hour apart, both ways.
        XCTAssertEqual(ServiceWindow.hours(open: 600, close: 660).movingOpen(by: 10), .hours(open: 600, close: 660))
        XCTAssertEqual(ServiceWindow.hours(open: 600, close: 660).movingClose(by: -10), .hours(open: 600, close: 660))
        // No later than 06:00 the next morning.
        XCTAssertEqual(ServiceWindow.hours(open: 360, close: 1800).movingClose(by: 10), .hours(open: 360, close: 1800))
        XCTAssertEqual(ServiceWindow.allDay.movingOpen(by: 10), .allDay)
        XCTAssertEqual(ServiceWindow.allDay.movingClose(by: -10), .allDay)
        // The card and a built line agree.
        let card = LineConfirmation(name: "Main").movingOpen(by: -30).movingClose(by: 70)
        XCTAssertEqual(card.window, standard.movingOpen(by: -30).movingClose(by: 70))
    }

    func testTheHoursReadAsClockTimes() {
        XCTAssertEqual(ServiceWindow.standard.firstTrainText, "06:00")
        XCTAssertEqual(ServiceWindow.standard.lastTrainText(in: .english), "24:00")
        XCTAssertEqual(ServiceWindow.hours(open: 330, close: 1500).lastTrainText(in: .english), "01:00 next day")
        XCTAssertEqual(ServiceWindow.hours(open: 330, close: 1500).lastTrainText(in: .traditionalChinese), "翌日 01:00")
        XCTAssertEqual(ServiceWindow.hours(open: 330, close: 1380).lastTrainText(in: .traditionalChinese), "23:00")
        XCTAssertNil(ServiceWindow.allDay.firstTrainText)
        XCTAssertNil(ServiceWindow.allDay.lastTrainText(in: .english))
    }

    // MARK: - The session

    /// Each move is one GameCore command, and the message says the new
    /// time; a move that cannot go further, or a line running all day,
    /// changes nothing.
    func testTheSessionMovesTheHoursThroughGameCore() async throws {
        try await MainActor.run {
            var expected = try Self.makeLineWorld()
            let session = GameSession(world: expected, language: .english)
            XCTAssertEqual(session.selectedLineID, Self.main)

            session.moveSelectedLineFirstTrain(by: -30)
            try expected.setLineServiceWindow(Self.main, to: .hours(open: 330, close: 1440))
            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Main's first train now leaves at 05:30."))

            session.moveSelectedLineLastTrain(by: 30)
            try expected.setLineServiceWindow(Self.main, to: .hours(open: 330, close: 1470))
            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Main's last train now leaves at 00:30 next day."))

            let chinese = GameSession(world: session.world, language: .traditionalChinese)
            chinese.moveSelectedLineLastTrain(by: -90)
            try expected.setLineServiceWindow(Self.main, to: .hours(open: 330, close: 1380))
            XCTAssertEqual(chinese.world, expected)
            XCTAssertEqual(chinese.message?.text, "Main 末班車改為 23:00。")
            session.moveSelectedLineLastTrain(by: -90)
            XCTAssertEqual(session.world, expected)

            // At the edge of the day nothing moves.
            session.moveSelectedLineFirstTrain(by: -330)
            try expected.setLineServiceWindow(Self.main, to: .hours(open: 0, close: 1380))
            let atMidnight = session.world
            session.moveSelectedLineFirstTrain(by: -10)
            XCTAssertEqual(session.world, atMidnight)
            XCTAssertEqual(session.world, expected)

            // All day has no first or last train to move.
            session.setSelectedLineAllDay(true)
            let allDay = session.world
            session.moveSelectedLineFirstTrain(by: 10)
            session.moveSelectedLineLastTrain(by: -10)
            XCTAssertEqual(session.world, allDay)
            XCTAssertEqual(session.world.line(id: Self.main)?.window, .allDay)
            // Turned off, it runs the new line's 06:00 to midnight again.
            session.setSelectedLineAllDay(false)
            XCTAssertEqual(session.world.line(id: Self.main)?.window, .standard)
        }
    }

    // MARK: - A real timetable

    /// A line with runs goes by its timetable, so it shows the first run's
    /// departure and the last's, past midnight the next day, and a line
    /// without runs shows none.
    func testALineWithATimetableShowsItsFirstAndLastTrain() throws {
        var world = try Self.makeLineWorld()
        XCTAssertNil(world.line(id: Self.main)?.timetableHours)
        XCTAssertNil(world.line(id: Self.main)?.timetableHoursText(in: .english))
        func run(from: Int, to: Int, leaving start: Int64) -> LineRun {
            LineRun(from: from, to: to, times: (0..<4).map { leg in
                let at = start + Int64(leg) * 300
                return LineRunTime(arrival: at, departure: at + (leg == 0 || leg == 3 ? 0 : 60))
            })
        }
        try world.setLineRuns(Self.main, to: [
            run(from: 0, to: 3, leaving: 12 * 3_600),
            run(from: 3, to: 0, leaving: 5 * 3_600 + 12 * 60),
            run(from: 0, to: 3, leaving: 24 * 3_600 + 20 * 60),
        ])
        let line = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertEqual(line.timetableHours?.first, 312)
        XCTAssertEqual(line.timetableHours?.last, 1460)
        XCTAssertEqual(
            line.timetableHoursText(in: .english),
            "Runs its real timetable: first train 05:12, last train 00:20 next day. Its times are not changed here."
        )
        XCTAssertEqual(line.timetableHoursText(in: .traditionalChinese), "照真實時刻表行駛：首班車 05:12、末班車 翌日 00:20。時刻不能在這裡改。")
    }
}
