package io.github.a91453.railwaygame

/*
 * Decision 2149 (iOS decisions 211 and 1107): Taiwan's public holidays worked
 * out year by year, a 1:1 port of GameCore's `Passenger/TaiwanHolidays.swift`.
 *
 * Follows the 紀念日及節日實施條例 (2025 amendment): fixed commemorative days,
 * Lunar New Year (5 days from the day before New Year's Eve through the third
 * day, weekend days made up on working days after), Children's Day and
 * Qingming (moving Children's Day to 4/3 or 4/5 when both fall on 4/4), and
 * weekend make-up days (Saturday -> previous working day, Sunday -> next
 * working day), merged with adjacent weekend days into runs scaled by
 * [HolidayDisruptionLevel].
 *
 * Lunar dates from 2025 to 2100 come from the Hong Kong Observatory
 * Gregorian-lunar tables (UTC+8); years outside 2025..2100 wrap by the 19-year
 * Metonic cycle. Reuses [HolidayKind], [GameHoliday], [HolidayRun],
 * [GameHolidayCalendar] and [TaiwanHolidays.Week] already in this package.
 * Pure values and whole numbers only; where Swift traps on overflow, this
 * throws [ArithmeticException]. Change iOS first: the unit tests lock the
 * Swift source directly.
 */

/** One Taiwanese day off in a year and its holiday kind (iOS `(day: Int64, kind: HolidayKind)`). */
internal data class TaiwanHolidayDayOff(
    val day: Long,
    val kind: HolidayKind,
)

/**
 * Pure 1:1 port of GameCore's `Passenger/TaiwanHolidays.swift`, including
 * [HolidayDisruptionLevel] scaling on [runs].
 */
internal object TaiwanHolidaysEngine {
    /** Taiwan's code in [HolidaysEngine.countries]. */
    const val COUNTRY: String = "TW"

    /** The real year of game year 0. */
    const val FIRST_GAME_YEAR: Long = 2_026L

    /** The real year of [lunarDates]' first row. */
    const val FIRST_TABLE_YEAR: Long = 2_025L

    /** Years after which the lunar dates wrap outside 2025..2100 (Metonic cycle). */
    const val CYCLE: Long = 19L

    /** Search margin in days around `[from, through]` so boundary runs are whole. */
    const val RUNS_MARGIN: Long = 31L

    /**
     * For each real year from 2025 to 2100 (76 rows), the Gregorian month and
     * day (MMDD) of Lunar New Year, Qingming, Dragon Boat Festival and
     * Mid-Autumn Festival.
     */
    val lunarDates: List<List<Int>> = listOf(
        listOf(129, 404, 531, 1006), // 2025
        listOf(217, 405, 619, 925), // 2026
        listOf(206, 405, 609, 915), // 2027
        listOf(126, 404, 528, 1003), // 2028
        listOf(213, 404, 616, 922), // 2029
        listOf(203, 405, 605, 912), // 2030
        listOf(123, 405, 624, 1001), // 2031
        listOf(211, 404, 612, 919), // 2032
        listOf(131, 404, 601, 908), // 2033
        listOf(219, 405, 620, 927), // 2034
        listOf(208, 405, 610, 916), // 2035
        listOf(128, 404, 530, 1004), // 2036
        listOf(215, 404, 618, 924), // 2037
        listOf(204, 405, 607, 913), // 2038
        listOf(124, 405, 527, 1002), // 2039
        listOf(212, 404, 614, 920), // 2040
        listOf(201, 404, 603, 910), // 2041
        listOf(122, 404, 622, 928), // 2042
        listOf(210, 405, 611, 917), // 2043
        listOf(130, 404, 531, 1005), // 2044
        listOf(217, 404, 619, 925), // 2045
        listOf(206, 404, 608, 915), // 2046
        listOf(126, 405, 529, 1004), // 2047
        listOf(214, 404, 615, 922), // 2048
        listOf(202, 404, 604, 911), // 2049
        listOf(123, 404, 623, 930), // 2050
        listOf(211, 405, 613, 919), // 2051
        listOf(201, 404, 601, 907), // 2052
        listOf(219, 404, 620, 926), // 2053
        listOf(208, 404, 610, 916), // 2054
        listOf(128, 405, 530, 1005), // 2055
        listOf(215, 404, 617, 924), // 2056
        listOf(204, 404, 606, 913), // 2057
        listOf(124, 404, 625, 1002), // 2058
        listOf(212, 405, 614, 921), // 2059
        listOf(202, 404, 603, 909), // 2060
        listOf(121, 404, 622, 928), // 2061
        listOf(209, 404, 611, 917), // 2062
        listOf(129, 405, 601, 1006), // 2063
        listOf(217, 404, 619, 925), // 2064
        listOf(205, 404, 608, 915), // 2065
        listOf(126, 404, 528, 1003), // 2066
        listOf(214, 405, 616, 923), // 2067
        listOf(203, 404, 604, 911), // 2068
        listOf(123, 404, 623, 929), // 2069
        listOf(211, 404, 613, 919), // 2070
        listOf(131, 405, 602, 908), // 2071
        listOf(219, 404, 620, 926), // 2072
        listOf(207, 404, 610, 916), // 2073
        listOf(127, 404, 530, 1005), // 2074
        listOf(215, 404, 617, 924), // 2075
        listOf(205, 404, 606, 912), // 2076
        listOf(124, 404, 624, 1001), // 2077
        listOf(212, 404, 614, 920), // 2078
        listOf(202, 404, 604, 910), // 2079
        listOf(122, 404, 622, 928), // 2080
        listOf(209, 404, 611, 917), // 2081
        listOf(129, 404, 601, 1006), // 2082
        listOf(217, 404, 619, 926), // 2083
        listOf(206, 404, 607, 914), // 2084
        listOf(126, 404, 527, 1003), // 2085
        listOf(214, 404, 615, 922), // 2086
        listOf(203, 404, 605, 911), // 2087
        listOf(124, 404, 623, 929), // 2088
        listOf(210, 404, 613, 918), // 2089
        listOf(130, 404, 602, 908), // 2090
        listOf(218, 404, 621, 927), // 2091
        listOf(207, 404, 609, 916), // 2092
        listOf(127, 404, 529, 1005), // 2093
        listOf(215, 404, 617, 924), // 2094
        listOf(205, 404, 606, 913), // 2095
        listOf(125, 404, 624, 930), // 2096
        listOf(212, 404, 614, 920), // 2097
        listOf(201, 404, 604, 909), // 2098
        listOf(121, 404, 623, 929), // 2099
        listOf(209, 405, 612, 918), // 2100
    )

    /**
     * The lunar dates `[lunarNewYear, qingming, dragonBoat, midAutumn]` (MMDD)
     * of real year [ofRealYear], from the table or the year a multiple of
     * [CYCLE] years away inside it.
     */
    fun lunarDates(ofRealYear: Long): List<Int> {
        val last = FIRST_TABLE_YEAR + lunarDates.size.toLong() - 1L
        var inside = ofRealYear
        if (inside > last) {
            val steps = Math.addExact(Math.subtractExact(inside, last), CYCLE - 1L) / CYCLE
            inside = Math.subtractExact(inside, Math.multiplyExact(steps, CYCLE))
        } else if (inside < FIRST_TABLE_YEAR) {
            val steps = Math.addExact(Math.subtractExact(FIRST_TABLE_YEAR, inside), CYCLE - 1L) / CYCLE
            inside = Math.addExact(inside, Math.multiplyExact(steps, CYCLE))
        }
        return lunarDates[(inside - FIRST_TABLE_YEAR).toInt()]
    }

    /** The game day of month and day [mmdd] in game year [inYear]. */
    fun day(mmdd: Int, inYear: Long): Long = TaiwanHolidays.Week.GAME.day(mmdd, inYear)

    /**
     * Game year [inYear]'s days off (game year 0 is 2026), each with its
     * holiday kind, on [on] (defaults to [TaiwanHolidays.Week.GAME]).
     */
    fun daysOff(inYear: Long, on: TaiwanHolidays.Week = TaiwanHolidays.Week.GAME): List<TaiwanHolidayDayOff> {
        val lunar = lunarDates(ofRealYear = Math.addExact(FIRST_GAME_YEAR, inYear))
        val off = ArrayList<TaiwanHolidayDayOff>()
        val taken = HashSet<Long>()
        fun isFree(day: Long): Boolean = !on.isWeekend(day) && day !in taken
        fun take(day: Long, kind: HolidayKind) {
            off.add(TaiwanHolidayDayOff(day, kind))
            taken.add(day)
        }
        // The days off of one day, by date; Children's Day and Qingming keep
        // the Qingming holiday's name.
        val qingming = lunar[1]
        var children = 404
        if (qingming == 404) {
            children = if (on.weekday(on.day(404, inYear)) == 4) 405 else 403
        }
        val dates = listOf(
            101 to HolidayKind.NEW_YEAR,
            228 to HolidayKind.PEACE_MEMORIAL,
            children to HolidayKind.QINGMING,
            qingming to HolidayKind.QINGMING,
            501 to HolidayKind.LABOUR_DAY,
            lunar[2] to HolidayKind.DRAGON_BOAT,
            lunar[3] to HolidayKind.MID_AUTUMN,
            928 to HolidayKind.TEACHERS_DAY,
            1010 to HolidayKind.NATIONAL_DAY,
            1025 to HolidayKind.RETROCESSION_DAY,
            1225 to HolidayKind.CONSTITUTION_DAY,
        )
        // Stable sort preserves `dates` order on ties (e.g. Mid-Autumn before Teachers' Day in 2042).
        val single = dates.map { (mmdd, kind) -> TaiwanHolidayDayOff(on.day(mmdd, inYear), kind) }.sortedBy { it.day }
        // The Lunar New Year (the day before New Year's Eve to the third day)
        // and the holidays on working days first, on their days; then weekend
        // days are made up: Lunar New Year's on working days after, a Saturday
        // on the working day before, a Sunday on the working day after.
        val newYear = on.day(lunar[0], inYear)
        val spring = Math.subtractExact(newYear, 2L)..Math.addExact(newYear, 2L)
        for (day in spring) {
            take(day, HolidayKind.SPRING_FESTIVAL)
        }
        for (holiday in single) {
            if (!on.isWeekend(holiday.day) && holiday.day !in taken) {
                take(holiday.day, holiday.kind)
            }
        }
        var madeUp = Math.addExact(newYear, 3L)
        for (day in spring) {
            if (!on.isWeekend(day)) continue
            while (!isFree(madeUp)) {
                madeUp = Math.addExact(madeUp, 1L)
            }
            take(madeUp, HolidayKind.SPRING_FESTIVAL)
        }
        // Two holidays on one weekend day make up one day, as two on one
        // working day give one.
        val madeUpFor = HashSet<Long>()
        for (holiday in single) {
            if (!on.isWeekend(holiday.day) || !madeUpFor.add(holiday.day)) continue
            val step = if (on.weekday(holiday.day) == 6) -1L else 1L
            var day = Math.addExact(holiday.day, step)
            while (!isFree(day)) {
                day = Math.addExact(day, step)
            }
            take(day, holiday.kind)
        }
        return off.sortedBy { it.day }
    }

    /**
     * The runs of days off on any day from [from] through [through], by start:
     * each run joins contiguous days off and weekend days, named after the
     * holiday among them adding the most (the first when two add as much),
     * scaled by [level].
     */
    fun runs(from: Long, through: Long, level: HolidayDisruptionLevel = HolidayDisruptionLevel.STANDARD): List<HolidayRun> {
        val low = Math.subtractExact(from, RUNS_MARGIN)
        val high = Math.addExact(through, RUNS_MARGIN)
        val off = HashMap<Long, HolidayKind>()
        for (gameYear in GameHolidayCalendar.yearOfDay(low)..GameHolidayCalendar.yearOfDay(high)) {
            for ((day, kind) in daysOff(inYear = gameYear)) {
                val existing = off[day]
                if (existing == null || boost(of = existing) < boost(of = kind)) {
                    off[day] = kind
                }
            }
        }
        val runs = ArrayList<HolidayRun>()
        var day = low
        while (day <= high) {
            if (off[day] == null && !GameHolidayCalendar.isWeekend(day)) {
                day = Math.addExact(day, 1L)
                continue
            }
            val start = day
            var kind: HolidayKind? = null
            while (day <= high && (off[day] != null || GameHolidayCalendar.isWeekend(day))) {
                val today = off[day]
                if (today != null && (kind == null || boost(of = kind) < boost(of = today))) {
                    kind = today
                }
                day = Math.addExact(day, 1L)
            }
            if (kind != null && day > from && start <= through) {
                val date = GameHolidayCalendar.dateOfDay(start)
                val base = boost(of = kind)
                val holiday = GameHoliday(kind, date.month, date.day, Math.subtractExact(day, start), base)
                runs.add(HolidayRun(holiday, start, day, level.scaled(base)))
            }
        }
        return runs
    }

    /** What [of] adds to demand at the standard level: its row's in [HolidaysEngine.countries]. */
    fun boost(of: HolidayKind): Long =
        HolidaysEngine.countries[COUNTRY]?.firstOrNull { it.kind == of }?.boost ?: 0L
}
