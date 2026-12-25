package io.github.a91453.railwaygame

/*
 * Decision 2164 (iOS decision 1107): the game's calendar, a 1:1 port of
 * GameCore's `Time/GameCalendar.swift`. The Gregorian calendar, game day 0
 * being 1 January 2026 (game year 0), a month at its real length and
 * 29 February in a leap year. The week is not the calendar's: day 0 stays a
 * Monday ([GameHolidayCalendar.weekday]).
 *
 * The day count is Howard Hinnant's `days_from_civil` and `civil_from_days`
 * (public domain, "chrono-Compatible Low-Level Date Algorithms"), in whole
 * numbers and right for any day, also before day 0. No date, locale or time
 * zone of the platform is asked, so every JDK and device gives the same days.
 *
 * A date is decision 1729's [GameCalendarDate]. [GameHolidayCalendar] keeps
 * the few of these rules the holidays need and wraps round past a `Long`;
 * this is the whole of the calendar, and throws an [ArithmeticException]
 * where Swift traps. Change iOS first: the tests read the Swift source.
 */
internal object GameCalendar {
    /** The real year of game year 0. */
    const val FIRST_REAL_YEAR: Long = 2026L

    /** Days in a common year. */
    const val COMMON_YEAR_DAYS: Long = 365L

    /** Days in the longest year, a leap year. */
    const val LONGEST_YEAR_DAYS: Long = 366L

    /** Days from 1 January 1970 to 1 January of [FIRST_REAL_YEAR]. */
    val EPOCH: Long = daysFromCivil(FIRST_REAL_YEAR, 1L, 1L)

    /** A day counted out in the real calendar. */
    data class Civil(val year: Long, val month: Long, val day: Long)

    /** Whether game year [year] is a leap year. */
    fun isLeap(year: Long): Boolean {
        val real = Math.addExact(FIRST_REAL_YEAR, year)
        return real % 4L == 0L && (real % 100L != 0L || real % 400L == 0L)
    }

    /** Days in game year [year]: 365, or 366 in a leap year. */
    fun daysInYear(year: Long): Long = if (isLeap(year)) LONGEST_YEAR_DAYS else COMMON_YEAR_DAYS

    /** Days in month [month] (1 to 12) of game year [year]. */
    fun daysInMonth(month: Int, year: Long): Int = when (month) {
        2 -> if (isLeap(year)) 29 else 28
        4, 6, 9, 11 -> 30
        else -> 31
    }

    /** The game day of [date]. A day past its month's end runs on into the next month, as a day before the first runs back. */
    fun day(date: GameCalendarDate): Long = day(date.year, date.month, date.day)

    /** The game day of day [day] of month [month] of game year [year]. */
    fun day(year: Long, month: Int, day: Int): Long {
        val first = Math.subtractExact(daysFromCivil(Math.addExact(FIRST_REAL_YEAR, year), month.toLong(), 1L), EPOCH)
        return Math.subtractExact(Math.addExact(first, day.toLong()), 1L)
    }

    /** The date of game day [day]. */
    fun date(ofDay: Long): GameCalendarDate {
        val civil = civilFromDays(Math.addExact(ofDay, EPOCH))
        return GameCalendarDate(year = civil.year - FIRST_REAL_YEAR, month = civil.month.toInt(), day = civil.day.toInt())
    }

    /** The game year game day [ofDay] is in, from 0. */
    fun year(ofDay: Long): Long = date(ofDay).year

    /** The first game day of game year [ofYear]. */
    fun firstDay(ofYear: Long): Long = day(ofYear, 1, 1)

    /** The day of its year game day [day] is, from 0 (1 January). */
    fun dayOfYear(day: Long): Long = Math.subtractExact(day, firstDay(ofYear = year(ofDay = day)))

    /** The month game day [ofDay] is in, counted from January of game year 0 (0): `12 × year + month − 1`. */
    fun monthIndex(ofDay: Long): Long {
        val date = date(ofDay)
        return Math.addExact(Math.multiplyExact(12L, date.year), (date.month - 1).toLong())
    }

    /** The first game day of the month [monthIndex] counts as [index]. */
    fun firstDayOfMonthIndex(index: Long): Long {
        val year = floorDivide(index, 12L)
        val month = Math.subtractExact(index, Math.multiplyExact(12L, year)).toInt() + 1
        return day(year, month, 1)
    }

    /** The last game day of month [ofMonth] of game year [year]. */
    fun lastDay(ofMonth: Int, year: Long): Long = day(year, ofMonth, daysInMonth(ofMonth, year))

    /** Game day [day] [years] years on, on the same date: 29 February on to a common year falls on 28 February. */
    fun dayPlusYears(day: Long, years: Long): Long {
        val date = date(ofDay = day)
        val year = Math.addExact(date.year, years)
        return day(year, date.month, minOf(date.day, daysInMonth(date.month, year)))
    }

    /** `value ÷ divisor` rounded down, for a positive [divisor]. */
    fun floorDivide(value: Long, divisor: Long): Long = GameTime.floorDivide(value, divisor)

    /** Days from 1 January 1970 to the date (Hinnant's `days_from_civil`). */
    fun daysFromCivil(year: Long, month: Long, day: Long): Long {
        val y = if (month <= 2L) Math.subtractExact(year, 1L) else year
        val era = floorDivide(y, 400L)
        val yearOfEra = Math.subtractExact(y, Math.multiplyExact(era, 400L))
        val shiftedMonth = Math.addExact(month, 9L) % 12L
        val dayOfYear = Math.subtractExact(Math.addExact((153L * shiftedMonth + 2L) / 5L, day), 1L)
        val dayOfEra = Math.addExact(yearOfEra * 365L + yearOfEra / 4L - yearOfEra / 100L, dayOfYear)
        return Math.subtractExact(Math.addExact(Math.multiplyExact(era, 146_097L), dayOfEra), 719_468L)
    }

    /** The year, month and day of day [days] from 1 January 1970 (Hinnant's `civil_from_days`). */
    fun civilFromDays(days: Long): Civil {
        val z = Math.addExact(days, 719_468L)
        val era = floorDivide(z, 146_097L)
        val dayOfEra = Math.subtractExact(z, Math.multiplyExact(era, 146_097L))
        val yearOfEra = (dayOfEra - dayOfEra / 1_460L + dayOfEra / 36_524L - dayOfEra / 146_096L) / 365L
        val dayOfYear = dayOfEra - (365L * yearOfEra + yearOfEra / 4L - yearOfEra / 100L)
        val shiftedMonth = (5L * dayOfYear + 2L) / 153L
        val day = dayOfYear - (153L * shiftedMonth + 2L) / 5L + 1L
        val month = if (shiftedMonth < 10L) shiftedMonth + 3L else shiftedMonth - 9L
        val year = yearOfEra + era * 400L
        return Civil(if (month <= 2L) year + 1L else year, month, day)
    }
}
