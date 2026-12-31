import GameCore
import GamePresentation
import XCTest

final class DisplayTextTests: XCTestCase {
    /// Stage F3c: the stations and the track network's edges; the grid's
    /// track tiles are gone.
    func testNetworkSummaryCountsStationsAndEdges() throws {
        var world = try makeWorld(balance: 100_000)
        XCTAssertEqual(world.networkSummary(in: .english), "0 stations · 0 track sections")
        XCTAssertEqual(world.networkSummary(in: .traditionalChinese), "0 座車站 · 0 段軌道")

        try world.buildStation(named: "Central", at: PlanPoint(x: 512, y: 512))
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 512, y: 1_536))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 1_536, y: 1_536))
        try world.buildTrackEdge(from: west, to: east)
        XCTAssertEqual(world.networkSummary(in: .english), "1 station · 1 track section")

        try world.buildStation(named: "Harbor", at: PlanPoint(x: 3_584, y: 512))
        let far = try world.buildTrackNode(at: WorldCoordinate(x: 2_560, y: 1_536))
        try world.buildTrackEdge(from: east, to: far)
        XCTAssertEqual(world.networkSummary(in: .english), "2 stations · 2 track sections")
        XCTAssertEqual(world.networkSummary(in: .traditionalChinese), "2 座車站 · 2 段軌道")
    }

    /// Stage F3d: the map's VoiceOver label gives how far the world reaches
    /// in kilometres, to the nearest tenth, not a count of tiles.
    func testTheMapLabelGivesTheWorldsSizeInKilometres() throws {
        XCTAssertEqual(WorldBounds.standard.mapLabel(in: .english), "Map, 16.4 by 16.4 kilometres")
        XCTAssertEqual(WorldBounds.standard.mapLabel(in: .traditionalChinese), "地圖，16.4 × 16.4 公里")
        // An old save's 512 × 384 m: 0.512 and 0.384 km.
        XCTAssertEqual(try WorldBounds(width: 32_768, height: 24_576).mapLabel(in: .english), "Map, 0.5 by 0.4 kilometres")
        // 50 m rounds up to a tenth; a unit rounds down to none.
        XCTAssertEqual(try WorldBounds(width: 1, height: 3_200).mapLabel(in: .traditionalChinese), "地圖，0.0 × 0.1 公里")
    }
}

final class ErrorMessageTests: XCTestCase {
    func testEveryGameErrorHasAPlayerMessage() {
        let point = PlanPoint(x: 4_096, y: 7_168)
        let messages: [GameError: String] = [
            .invalidMapSize(width: 0, height: 5_120): "A map 0 m by 80 m is not supported.",
            .outOfBounds(point): "x 64 m, y 112 m is outside the map.",
            .invalidName: "Enter a name.",
            .insufficientFunds(required: 50_000, available: 1_234):
                "Not enough cash: this costs \(Money(50_000).moneyText) and you have \(Money(1_200).moneyText).",
            .unknownTrain(TrainID(rawValue: 3)): "That train is no longer there.",
            .trainAlreadyPlaced(TrainID(rawValue: 3)): "That train is already on the track.",
            .trainNotPlaced(TrainID(rawValue: 3)): "That train is not on the track.",
            .invalidTrainPosition: "A train can only be placed on the track, with track behind it for all its cars.",
            .invalidMovementRate: "A train's rate cannot be negative.",
            .invalidContinuation: "The train cannot follow that path: each step must lead to joined track, without turning back.",
            .clockOverflow: "Game time cannot advance any further.",
            .idsExhausted: "This game has no IDs left for anything more of this kind.",
            .invalidTimetable:
                "A timetable's times cannot be negative or go back: each stop leaves no earlier than it arrives, and no later than the next stop arrives. A repeating timetable needs a stop, and a period long enough to start again without going back.",
            .unknownStation(StationID(rawValue: 3)): "That station is no longer there.",
            .trainServiceActive(TrainID(rawValue: 3)): "That train is running its timetable. Stop its service first.",
            .trainServiceNotActive(TrainID(rawValue: 3)): "That train is not running a timetable.",
            .noTimetable(TrainID(rawValue: 3)): "That train has no timetable to run.",
            .trainNotAtFirstStop(TrainID(rawValue: 3)):
                "That train must be stopped at its timetable's first station to start its service.",
            .unknownLine(LineID(rawValue: 3)): "That line is no longer there.",
            .invalidLineStops: "A line calls at two stations or more, and not at the same station twice in a row. A ring calls at three or more, and not at the same station first and last.",
            .invalidTrainPerformance: "That acceleration, braking or top speed is out of range.",
            .invalidServiceWindow: "A line opens between 00:00 and 23:59 and closes after it opens, by 06:00 the next morning.",
            .invalidTrainsInService: "A line runs from 0 to 1,000 trains at each level.",
            .invalidServiceDay: "The day's service levels must start at 00:00 and change at later times within the day.",
            .invalidHeadway: "A target headway must be between 2 minutes and 24 hours.",
            .trainOnLine(TrainID(rawValue: 3)): "That train runs for a line. Take it off the line first.",
            .trainNotOnLine(TrainID(rawValue: 3)): "That train is not on a line.",
            .invalidLinePattern: "A pattern calls at two of its line's stops or more, in the line's order. A ring has no patterns.",
            .unknownLinePattern(2): "The line has no pattern #3.",
            .invalidTrainLength: "A train has 1 to 16 cars.",
            .trackReserved(TrainID(rawValue: 3)): "A train's route runs over that track. Wait for it to pass.",
            .trainsShareTrack(TrainID(rawValue: 2), TrainID(rawValue: 3)):
                "Two trains need the same track, so traffic control can't be turned on. Move one of them first.",
            .invalidStationDemand: "A station starts 0 to 1,000,000 trips a day.",
        ]

        for (error, message) in messages {
            XCTAssertEqual(error.playerMessage(in: .english), message)
        }
    }

    func testCountsUseThousandsSeparators() {
        XCTAssertEqual(Int64(0).groupedText, "0")
        XCTAssertEqual(Int64(999).groupedText, "999")
        XCTAssertEqual(Int64(1_000).groupedText, "1,000")
        XCTAssertEqual(Int64(1_000_000).groupedText, "1,000,000")
        XCTAssertEqual(Int64(-12_345).groupedText, "-12,345")
        XCTAssertEqual(Int64.min.groupedText, "-9,223,372,036,854,775,808")
    }
}

final class GameTimeDisplayTests: XCTestCase {
    func testGameTimeShowsDayAndTimeOfDay() {
        XCTAssertEqual(GameTime.zero.displayText(in: .english), "Day 1 · 00:00")
        XCTAssertEqual(GameTime(minutes: 9).displayText(in: .english), "Day 1 · 00:09")
        XCTAssertEqual(GameTime(minutes: 8 * 60 + 30).displayText(in: .english), "Day 1 · 08:30")
        XCTAssertEqual(GameTime(minutes: 1_439).displayText(in: .english), "Day 1 · 23:59")
        XCTAssertEqual(GameTime(minutes: 1_440).displayText(in: .english), "Day 2 · 00:00")
        XCTAssertEqual(GameTime(minutes: 10 * 1_440 + 61).displayText(in: .english), "Day 11 · 01:01")
    }

    func testTimesBeforeTheStartCountBackwards() {
        XCTAssertEqual(GameTime(minutes: -1).displayText(in: .english), "Day 0 · 23:59")
    }

    func testTheSecondsShowWhenTheyMatter() {
        XCTAssertEqual(GameTime(seconds: 8 * 3_600 + 30 * 60 + 15).displayTextWithSeconds(in: .english), "Day 1 · 08:30:15")
        XCTAssertEqual(GameTime(seconds: 8 * 3_600 + 30 * 60 + 15).displayText(in: .english), "Day 1 · 08:30")
        XCTAssertEqual(GameTime(seconds: -1).displayTextWithSeconds(in: .english), "Day 0 · 23:59:59")
        // The HUD: whole minutes at a minute a tick or more, seconds below
        // that or between two minutes.
        XCTAssertEqual(GameClock(now: GameTime(minutes: 90), speed: .normal).displayText(in: .english), "Day 1 · 01:30")
        XCTAssertEqual(GameClock(now: GameTime(minutes: 90), speed: .paused).displayText(in: .english), "Day 1 · 01:30")
        XCTAssertEqual(GameClock(now: GameTime(minutes: 90), speed: .x60).displayText(in: .english), "Day 1 · 01:30:00")
        XCTAssertEqual(GameClock(now: GameTime(seconds: 5_401), speed: .paused).displayText(in: .english), "Day 1 · 01:30:01")
    }

    func testSpeedLabels() {
        XCTAssertEqual(GameSpeed.allCases.map { $0.label(in: .english) }, ["Pause", "1×", "10×", "60×", "600×", "1200×", "6000×"])
        XCTAssertEqual(
            GameSpeed.allCases.map { $0.accessibilityName(in: .english) },
            ["Paused", "Real time", "10 times real time", "60 times real time", "600 times real time", "1200 times real time", "6000 times real time, fast forward"]
        )
    }

    // MARK: - The calendar (decisions 175, 1107)

    func testTheCalendarCountsTheRealMonthsAndDay0IsAMonday() {
        XCTAssertEqual(GameTime.zero.calendarText(in: .english), "Year 1 · Jan 1 (Mon) 00:00")
        XCTAssertEqual(GameTime.zero.calendarText(in: .traditionalChinese), "第 1 年 1 月 1 日（一）00:00")
        // Year 2, 7 May: day 365 + (31 + 28 + 31 + 30) + 6 = 491, a Tuesday
        // (the game's week: day 0 is a Monday).
        let day = GameTime(seconds: 491 * GameTime.secondsPerDay + 8 * 3_600 + 40 * 60)
        XCTAssertEqual(day.calendarText(in: .traditionalChinese), "第 2 年 5 月 7 日（二）08:40")
        XCTAssertEqual(day.calendarText(in: .english), "Year 2 · May 7 (Tue) 08:40")
        XCTAssertEqual(day.date.shortText(in: .traditionalChinese), "5/7（二）")
        // The sixth day is a Saturday; February has 28 days, 29 in a leap
        // year (the third, 2028); the last day of a year is 31 December.
        XCTAssertEqual(GameDate(day: 5).weekdayName(in: .traditionalChinese), "六")
        XCTAssertEqual(GameDate(day: 58).text(in: .english), "Year 1 · Feb 28 (Wed)")
        XCTAssertEqual(GameDate(day: 59).text(in: .english), "Year 1 · Mar 1 (Thu)")
        XCTAssertEqual(GameDate(day: 789).text(in: .english), "Year 3 · Feb 29 (Sat)")
        XCTAssertEqual(GameDate(day: 364).text(in: .english), "Year 1 · Dec 31 (Mon)")
        XCTAssertEqual(GameDate(day: 365).month, 1)
    }

    func testTheBoardsShorterClockKeepsTheYearAndTheWeekday() {
        // Decision 226: one row on a phone held sideways.
        let day = GameTime(seconds: 491 * GameTime.secondsPerDay + 8 * 3_600 + 40 * 60)
        XCTAssertEqual(day.shortCalendarText(in: .traditionalChinese), "2 年 5/7（二）08:40")
        XCTAssertEqual(day.shortCalendarText(in: .english), "Y2 May 7 (Tue) 08:40")
        XCTAssertLessThan(day.shortCalendarText(in: .traditionalChinese).count, day.calendarText(in: .traditionalChinese).count)
    }

    func testTheCalendarAgreesWithTheDemandsWeekdays() {
        for day in Int64(0)..<30 {
            XCTAssertEqual(GameDate(day: day).weekday, StationDemand.weekday(ofDay: day))
        }
    }
}
