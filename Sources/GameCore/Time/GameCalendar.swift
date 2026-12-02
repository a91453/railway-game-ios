// The game's calendar (ARCHITECTURE decision 1107): the Gregorian
// calendar, game day 0 being 1 January 2026, the year decision 154 took its
// holiday dates from and decision 211 counts as game year 0. Before it the
// game's year was 360 days of twelve 30-day months, so February had 30
// days; now a month has its real length and February 29 in a leap year.
//
// The week is not the calendar's: day 0 stays a Monday
// (`StationDemand.weekday(ofDay:)`), as every timetable and demand rule
// already counts it, so a date falls on another weekday than in the real
// 2026 (gap: none; a deliberate project change, decision 1107).
//
// The day count is Howard Hinnant's `days_from_civil` and
// `civil_from_days` (public domain, "chrono-Compatible Low-Level Date
// Algorithms"), written here in whole numbers with no Foundation, and
// right for any day, also before day 0.

/// A date of the game's calendar: its game year (from 0, game year 0 being
/// 2026), month (1 to 12) and day of the month (1 to 31).
public struct CalendarDate: Hashable, Sendable {
    /// The game year, from 0.
    public let year: Int64
    /// The month, 1 to 12.
    public let month: Int
    /// The day of the month, 1 to its length.
    public let day: Int

    public init(year: Int64, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }
}

/// The game's calendar (decision 1107).
public enum GameCalendar {
    /// The real year of game year 0.
    public static let firstRealYear: Int64 = 2026
    /// Days in a common year.
    public static let commonYearDays: Int64 = 365
    /// Days in the longest year, a leap year.
    public static let longestYearDays: Int64 = 366

    /// Days from 1 January 1970 to 1 January of ``firstRealYear``.
    static let epoch: Int64 = daysFromCivil(year: firstRealYear, month: 1, day: 1)

    /// Whether game year `year` is a leap year.
    public static func isLeap(_ year: Int64) -> Bool {
        let real = firstRealYear + year
        return real % 4 == 0 && (real % 100 != 0 || real % 400 == 0)
    }

    /// Days in game year `year`: 365, or 366 in a leap year.
    public static func days(inYear year: Int64) -> Int64 {
        isLeap(year) ? longestYearDays : commonYearDays
    }

    /// Days in month `month` (1 to 12) of game year `year`.
    public static func days(inMonth month: Int, ofYear year: Int64) -> Int {
        switch month {
        case 2: isLeap(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// The game day of `date`. A day past its month's end runs on into the
    /// next month, as a day before the first runs back.
    public static func day(of date: CalendarDate) -> Int64 {
        day(year: date.year, month: date.month, day: date.day)
    }

    /// The game day of day `day` of month `month` of game year `year`.
    public static func day(year: Int64, month: Int, day: Int) -> Int64 {
        daysFromCivil(year: firstRealYear + year, month: Int64(month), day: 1) - epoch + Int64(day) - 1
    }

    /// The date of game day `day`.
    public static func date(ofDay day: Int64) -> CalendarDate {
        let (year, month, dayOfMonth) = civilFromDays(day + epoch)
        return CalendarDate(year: year - firstRealYear, month: Int(month), day: Int(dayOfMonth))
    }

    /// The game year game day `day` is in, from 0.
    public static func year(ofDay day: Int64) -> Int64 {
        date(ofDay: day).year
    }

    /// The first game day of game year `year`.
    public static func firstDay(ofYear year: Int64) -> Int64 {
        self.day(year: year, month: 1, day: 1)
    }

    /// The day of its year game day `day` is, from 0 (1 January).
    public static func dayOfYear(_ day: Int64) -> Int64 {
        day - firstDay(ofYear: year(ofDay: day))
    }

    /// The month game day `day` is in, counted from January of game year 0
    /// (0): `12 × year + month − 1`.
    public static func monthIndex(ofDay day: Int64) -> Int64 {
        let date = date(ofDay: day)
        return 12 * date.year + Int64(date.month - 1)
    }

    /// The first game day of the month ``monthIndex(ofDay:)`` counts as
    /// `index`.
    public static func firstDay(ofMonthIndex index: Int64) -> Int64 {
        let year = floorDivide(index, 12)
        return self.day(year: year, month: Int(index - 12 * year) + 1, day: 1)
    }

    /// The last game day of month `month` of game year `year`.
    public static func lastDay(ofMonth month: Int, year: Int64) -> Int64 {
        self.day(year: year, month: month, day: days(inMonth: month, ofYear: year))
    }

    /// Game day `day` `years` years on, on the same date: 29 February on
    /// to a common year falls on 28 February.
    public static func day(_ day: Int64, plusYears years: Int64) -> Int64 {
        let date = date(ofDay: day)
        let year = date.year + years
        return self.day(year: year, month: date.month, day: min(date.day, days(inMonth: date.month, ofYear: year)))
    }

    /// `value ÷ divisor` rounded down, for a positive `divisor`.
    static func floorDivide(_ value: Int64, _ divisor: Int64) -> Int64 {
        let quotient = value / divisor
        return value % divisor < 0 ? quotient - 1 : quotient
    }

    /// Days from 1 January 1970 to the date (Hinnant's `days_from_civil`).
    static func daysFromCivil(year: Int64, month: Int64, day: Int64) -> Int64 {
        let y = month <= 2 ? year - 1 : year
        let era = floorDivide(y, 400)
        let yearOfEra = y - era * 400
        let shiftedMonth = (month + 9) % 12
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The year, month and day of day `days` from 1 January 1970
    /// (Hinnant's `civil_from_days`).
    static func civilFromDays(_ days: Int64) -> (year: Int64, month: Int64, day: Int64) {
        let z = days + 719_468
        let era = floorDivide(z, 146_097)
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400
        return (month <= 2 ? year + 1 : year, month, day)
    }
}
