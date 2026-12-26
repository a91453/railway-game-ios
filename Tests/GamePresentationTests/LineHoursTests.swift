import Foundation
import GameCore
import GamePresentation
import XCTest

/// Decision 1150: a built line's first and last train, moved in the lines
/// panel ten minutes at a time by the new line card's rules, through
/// GameCore's ``GameWorld/setLineServiceWindow(_:to:)``; a line with a real
/// timetable moves them a run at a time instead, leaving out the runs
/// before the first train and after the last (its later note).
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

    // MARK: - Discovering the controls (decision 1625)

    func testTheOverviewFollowsTheAllDaySwitchAndBothSteppers() async throws {
        try await MainActor.run {
            let session = GameSession(world: try Self.makeLineWorld(), language: .english)
            session.setSelectedLineAllDay(true)
            let allDay = try XCTUnwrap(session.selectedLine)
            XCTAssertEqual(allDay.serviceHoursSummary(in: .traditionalChinese), "全天 24 小時 · 可自訂首末班車")
            XCTAssertEqual(allDay.serviceHoursSummary(in: .english), "Runs all day · Set first and last trains")
            XCTAssertEqual(allDay.serviceHoursSummary(in: .japanese), "24時間運行 · 始発と終電を設定")

            session.setSelectedLineAllDay(false)
            let standard = try XCTUnwrap(session.selectedLine)
            XCTAssertEqual(standard.serviceHoursSummary(in: .traditionalChinese), "首班車 06:00 · 末班車 24:00")
            XCTAssertEqual(standard.serviceHoursSummary(in: .english), "First train 06:00 · Last train 24:00")
            XCTAssertEqual(standard.serviceHoursSummary(in: .japanese), "始発 06:00 · 終電 24:00")

            session.moveSelectedLineFirstTrain(by: -LineConfirmation.minuteStep)
            session.moveSelectedLineLastTrain(by: LineConfirmation.minuteStep)
            let moved = try XCTUnwrap(session.selectedLine)
            XCTAssertEqual(moved.serviceHoursSummary(in: .traditionalChinese), "首班車 05:50 · 末班車 翌日 00:10")
            XCTAssertEqual(moved.serviceHoursSummary(in: .english), "First train 05:50 · Last train 00:10 next day")
            XCTAssertEqual(moved.serviceHoursSummary(in: .japanese), "始発 05:50 · 終電 翌日00:10")
        }
    }

    func testTheOverviewShowsOnlyTheRunsStillSent() throws {
        var world = try Self.makeTimetableWorld()
        let line = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertEqual(line.serviceHoursSummary(in: .traditionalChinese), "真實時刻表 · 05:12–翌日 00:20")
        XCTAssertEqual(line.serviceHoursSummary(in: .english), "Real timetable · 05:12–00:20 next day")
        XCTAssertEqual(line.serviceHoursSummary(in: .japanese), "実際のダイヤ · 05:12〜翌日00:20")

        try world.setLineRunHours(Self.main, to: LineRunHours(first: 43_200, last: 43_200))
        let noon = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertEqual(noon.serviceHoursSummary(in: .traditionalChinese), "真實時刻表 · 12:00–12:00")
        XCTAssertEqual(noon.serviceHoursSummary(in: .english), "Real timetable · 12:00–12:00")
        XCTAssertEqual(noon.serviceHoursSummary(in: .japanese), "実際のダイヤ · 12:00〜12:00")

        try world.setLineRunHours(Self.main, to: LineRunHours(first: 87_600, last: 87_600))
        let late = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertEqual(late.serviceHoursSummary(in: .traditionalChinese), "真實時刻表 · 翌日 00:20–翌日 00:20")
    }

    func testTheOverviewLeadsToTheSameHoursControlsAsTheLessons() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let panel = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/LinesPanel.swift"), encoding: .utf8)
        func function(_ name: String) throws -> String {
            let start = try XCTUnwrap(panel.range(of: "private func \(name)("), name)
            let end = try XCTUnwrap(panel.range(of: "\n    }", range: start.upperBound..<panel.endIndex), name)
            return String(panel[start.upperBound..<end.lowerBound])
        }

        let summary = try function("lineSummarySection")
        XCTAssertTrue(summary.contains(#".accessibilityIdentifier("line.summary.serviceHours")"#))
        XCTAssertTrue(summary.contains("line.serviceHoursSummary(in:") && summary.contains(".monospacedDigit()"))
        XCTAssertTrue(summary.contains("linePage = .settings"))
        let detail = try function("lineDetailSection")
        let settings = try XCTUnwrap(detail.range(of: "case .settings:"))
        XCTAssertTrue(detail[settings.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            .hasPrefix("HoursPart(host: self, line: line)"))
        // The section as a view of its own (decision 2271).
        XCTAssertTrue(panel.contains("var body: some View { host.serviceHoursSection(line) }"))
        let reveal = try XCTUnwrap(panel.range(of: ".onChange(of: RevealKey(session)"))
        XCTAssertTrue(panel[..<reveal.lowerBound].contains("HoursPart(host: self, line: line)"), "The lessons' scrolling form")
        let section = try function("serviceHoursSection")
        XCTAssertTrue(section.contains("hoursRows(line)"))
        XCTAssertFalse(try function("lineSection").contains("hoursRows(line)"))

        let rows = try function("hoursRows")
        for id in ["line.window", "line.hours.customize", "line.hours.timetable", "line.hours.whole"] {
            XCTAssertTrue(rows.contains(".accessibilityIdentifier(\"\(id)\")"), id)
        }
        for id in ["line.hours.first", "line.hours.last"] {
            XCTAssertEqual(rows.components(separatedBy: "id: \"\(id)\"").count - 1, 2, "Both kinds of line need \(id)")
        }
        XCTAssertTrue(rows.contains(".tutorialPanelTarget(.serviceHours)"))
        XCTAssertTrue(rows.contains(".id(TutorialTarget.serviceHours)"))
        XCTAssertTrue(rows.contains("if line.window == .allDay {"))
        XCTAssertTrue(rows.contains("session.setSelectedLineAllDay(false)"))
        let stepper = try function("hoursStepper")
        XCTAssertTrue(stepper.contains(".accessibilityIdentifier(id)"))
        for view in [summary, section, rows, stepper] {
            XCTAssertFalse(view.contains("ViewThatFits"), "CRASH101: keep the hours controls out of measured layouts")
            XCTAssertFalse(view.contains(".foregroundColor("))
        }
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

    /// Runs at 12:00, 05:12 and 00:20 the next day.
    private static func makeTimetableWorld() throws -> GameWorld {
        var world = try makeLineWorld()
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
        return world
    }

    /// A line with runs shows the first run's departure and the last's,
    /// past midnight the next day, and a line without runs shows none.
    func testALineWithATimetableShowsItsFirstAndLastTrain() throws {
        XCTAssertNil(try Self.makeLineWorld().line(id: Self.main)?.timetableHours)
        XCTAssertNil(try Self.makeLineWorld().line(id: Self.main)?.timetableHoursText(in: .english))
        let line = try XCTUnwrap(try Self.makeTimetableWorld().line(id: Self.main))
        XCTAssertEqual(line.runStarts, [18_720, 43_200, 87_600])
        XCTAssertEqual(line.timetableHours?.first, 312)
        XCTAssertEqual(line.timetableHours?.last, 1460)
        XCTAssertEqual(line.timetableFirstTrainText, "05:12")
        XCTAssertEqual(line.timetableLastTrainText(in: .english), "00:20 next day")
        XCTAssertEqual(
            line.timetableHoursText(in: .english),
            "Runs its whole real timetable. Move the first or last train to leave out the earliest or latest trains; the others keep their times."
        )
        // The whole timetable cannot reach further.
        XCTAssertNil(line.runHoursMovingFirst(by: -1))
        XCTAssertNil(line.runHoursMovingLast(by: 1))
    }

    /// Each move takes the first or last train one run on, leaving out the
    /// runs past it through GameCore's run hours; the runs it keeps keep
    /// their times, and the whole timetable comes back in one tap.
    func testTheSessionLeavesOutTheEarliestAndLatestRuns() async throws {
        try await MainActor.run {
            var expected = try Self.makeTimetableWorld()
            let session = GameSession(world: expected, language: .english)

            session.moveSelectedLineFirstRun(by: 1)
            try expected.setLineRunHours(Self.main, to: LineRunHours(first: 43_200, last: 87_600))
            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Main's first train now leaves at 12:00."))
            let line = try XCTUnwrap(session.world.line(id: Self.main))
            XCTAssertEqual(line.runsLeftOut.earlier, 1)
            XCTAssertEqual(line.runsLeftOut.later, 0)
            XCTAssertEqual(
                line.timetableHoursText(in: .english),
                "Leaves out 1 of its real timetable's trains: 1 before the first train and 0 after the last. The others keep their times."
            )
            XCTAssertEqual(line.timetableHoursText(in: .traditionalChinese), "真實時刻表有 1 班不開：首班車之前 1 班、末班車之後 0 班。其他班次時刻不變。")
            // Its runs keep their times.
            XCTAssertEqual(line.runs, try Self.makeTimetableWorld().line(id: Self.main)?.runs)

            session.moveSelectedLineLastRun(by: -1)
            try expected.setLineRunHours(Self.main, to: LineRunHours(first: 43_200, last: 43_200))
            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message?.text, "Main's last train now leaves at 12:00.")
            // The last train cannot go before the first.
            session.moveSelectedLineLastRun(by: -1)
            session.moveSelectedLineFirstRun(by: 1)
            XCTAssertEqual(session.world, expected)

            session.sendSelectedLineWholeTimetable()
            try expected.setLineRunHours(Self.main, to: nil)
            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message?.text, "Main runs its whole timetable again.")

            // Moved back to the timetable's own first train, it sends every
            // run, as before.
            session.moveSelectedLineFirstRun(by: 1)
            session.moveSelectedLineFirstRun(by: -1)
            XCTAssertNil(session.world.line(id: Self.main)?.runHours)
            XCTAssertEqual(session.world, expected)
        }
    }
}
