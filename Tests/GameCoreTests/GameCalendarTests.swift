@testable import GameCore
import XCTest

/// The game's calendar (decision 1107): the real months and leap years,
/// game day 0 being 1 January 2026.
final class GameCalendarTests: XCTestCase {
    func testFebruaryHasItsRealDays() {
        // 2026 (game year 0) is a common year: February has 28 days.
        XCTAssertEqual(GameCalendar.days(inMonth: 2, ofYear: 0), 28)
        XCTAssertEqual(GameCalendar.date(ofDay: 58), CalendarDate(year: 0, month: 2, day: 28))
        XCTAssertEqual(GameCalendar.date(ofDay: 59), CalendarDate(year: 0, month: 3, day: 1))
        // 2028 (game year 2) is a leap year: 29 February.
        XCTAssertTrue(GameCalendar.isLeap(2))
        XCTAssertEqual(GameCalendar.days(inMonth: 2, ofYear: 2), 29)
        XCTAssertEqual(GameCalendar.date(ofDay: 730 + 59), CalendarDate(year: 2, month: 2, day: 29))
        XCTAssertEqual(GameCalendar.date(ofDay: 730 + 60), CalendarDate(year: 2, month: 3, day: 1))
        // 2100 is not a leap year, 2000 (game year -26) is.
        XCTAssertFalse(GameCalendar.isLeap(74))
        XCTAssertTrue(GameCalendar.isLeap(-26))
    }

    func testEveryMonthHasItsRealLength() {
        XCTAssertEqual((1...12).map { GameCalendar.days(inMonth: $0, ofYear: 0) }, [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
        XCTAssertEqual((1...12).reduce(0) { $0 + GameCalendar.days(inMonth: $1, ofYear: 0) }, 365)
        XCTAssertEqual(GameCalendar.days(inYear: 0), 365)
        XCTAssertEqual(GameCalendar.days(inYear: 2), 366)
    }

    func testYearsBeginOnTheFirstOfJanuary() {
        XCTAssertEqual(GameCalendar.firstDay(ofYear: 0), 0)
        XCTAssertEqual(GameCalendar.firstDay(ofYear: 1), 365)
        XCTAssertEqual(GameCalendar.firstDay(ofYear: 2), 730)
        XCTAssertEqual(GameCalendar.firstDay(ofYear: 3), 1_096)
        XCTAssertEqual(GameCalendar.firstDay(ofYear: -1), -365)
        XCTAssertEqual(GameCalendar.year(ofDay: 364), 0)
        XCTAssertEqual(GameCalendar.year(ofDay: 365), 1)
        XCTAssertEqual(GameCalendar.year(ofDay: -1), -1)
        XCTAssertEqual(GameCalendar.date(ofDay: -1), CalendarDate(year: -1, month: 12, day: 31))
        XCTAssertEqual(GameCalendar.dayOfYear(1_095), 365)
        XCTAssertEqual(GameCalendar.date(ofDay: 1_095), CalendarDate(year: 2, month: 12, day: 31))
    }

    /// Every day from 2025 to 2430 goes to a date and back, and the next
    /// day is the next date.
    func testEveryDayGoesToItsDateAndBack() {
        var previous = GameCalendar.date(ofDay: -366)
        for day in Int64(-365)...Int64(148_000) {
            let date = GameCalendar.date(ofDay: day)
            XCTAssertEqual(GameCalendar.day(of: date), day)
            if previous.day < GameCalendar.days(inMonth: previous.month, ofYear: previous.year) {
                XCTAssertEqual(date, CalendarDate(year: previous.year, month: previous.month, day: previous.day + 1))
            } else if previous.month < 12 {
                XCTAssertEqual(date, CalendarDate(year: previous.year, month: previous.month + 1, day: 1))
            } else {
                XCTAssertEqual(date, CalendarDate(year: previous.year + 1, month: 1, day: 1))
            }
            previous = date
        }
    }

    func testMonthsAreCountedFromJanuaryOfYearZero() {
        XCTAssertEqual(GameCalendar.monthIndex(ofDay: 0), 0)
        XCTAssertEqual(GameCalendar.monthIndex(ofDay: 30), 0)
        XCTAssertEqual(GameCalendar.monthIndex(ofDay: 31), 1)
        XCTAssertEqual(GameCalendar.monthIndex(ofDay: 365), 12)
        XCTAssertEqual(GameCalendar.monthIndex(ofDay: -1), -1)
        XCTAssertEqual(GameCalendar.firstDay(ofMonthIndex: 1), 31)
        XCTAssertEqual(GameCalendar.firstDay(ofMonthIndex: 2), 59)
        XCTAssertEqual(GameCalendar.firstDay(ofMonthIndex: 12), 365)
        XCTAssertEqual(GameCalendar.firstDay(ofMonthIndex: -1), -31)
        XCTAssertEqual(GameCalendar.lastDay(ofMonth: 5, year: 0), 150)
        XCTAssertEqual(GameCalendar.lastDay(ofMonth: 11, year: 0), 333)
    }

    func testAYearOnIsTheSameDate() {
        XCTAssertEqual(GameCalendar.day(10, plusYears: 1), 375)
        // 29 February 2028 a year on is 28 February 2029.
        let leapDay = GameCalendar.day(year: 2, month: 2, day: 29)
        XCTAssertEqual(GameCalendar.date(ofDay: GameCalendar.day(leapDay, plusYears: 1)), CalendarDate(year: 3, month: 2, day: 28))
        XCTAssertEqual(GameCalendar.day(leapDay, plusYears: 4), GameCalendar.day(year: 6, month: 2, day: 29))
        XCTAssertEqual(GameCalendar.day(400, plusYears: -1), 35)
    }

    func testTheFinancePeriodsAreTheCalendars() {
        XCTAssertEqual(FinancePeriod.month.index(ofDay: 59), 2)
        XCTAssertEqual(FinancePeriod.month.days(inIndex: 1), 28)
        XCTAssertEqual(FinancePeriod.month.days(inIndex: 25), 29)
        XCTAssertEqual(FinancePeriod.year.index(ofDay: 364), 0)
        XCTAssertEqual(FinancePeriod.year.days(inIndex: 2), 366)
        XCTAssertEqual(FinancePeriod.week.index(ofDay: -1), -1)
        XCTAssertEqual(FinancePeriod.week.firstDay(ofIndex: 3), 21)
        XCTAssertEqual(FinancePeriod.day.days(inIndex: 9), 1)
    }
}
