package io.github.a91453.railwaygame

/*
 * Decision 1729: the game's calendar and holidays as GameCore keeps them,
 * for the station holiday forecast (iOS decision 1622) on Android, which has
 * no calendar JNI:
 * - GameCore `GameCalendar.swift` (decision 1107): the Gregorian calendar,
 *   game day 0 being 1 January 2026 (game year 0), Hinnant's
 *   `days_from_civil` / `civil_from_days` (public domain);
 * - `StationDemand.weekday(ofDay:)`: the game's own week, day 0 a Monday;
 * - `Holidays.swift` (decision 154): Hong Kong's, Japan's and Finland's
 *   fixed rows of `HolidayCalendar.countries`, `HolidayRun`, the
 *   `holidays(from:through:)` order, at the standard level;
 * - `TaiwanHolidays.swift` (decision 211): Taiwan's days off worked out for
 *   each year, with the lunar dates from 2025 to 2100 and the 19-year cycle
 *   outside them.
 * Pure Kotlin and whole numbers, the same days as iOS.
 */

/** A date of the game's calendar: game year (0 is 2026), month 1–12, day of the month. */
data class GameCalendarDate(val year: Long, val month: Int, val day: Int)

/** The holidays GameCore knows (iOS `HolidayKind`). */
enum class HolidayKind {
    NEW_YEAR, SPRING_FESTIVAL, PEACE_MEMORIAL, QINGMING, LABOUR_DAY, DRAGON_BOAT, MID_AUTUMN, NATIONAL_DAY,
    TEACHERS_DAY, RETROCESSION_DAY, CONSTITUTION_DAY, CHRISTMAS, EASTER, THANKSGIVING, EID_FITR, EID_ADHA,
    DIWALI, CHUSEOK, GOLDEN_WEEK, SONGKRAN, MIDSUMMER,
    ;

    /** iOS `HolidayKind.title(in:)`, Taiwan's words for Taiwan's holidays; Japanese from iOS's translation table. */
    fun title(language: AdvisorLanguage): String = when (this) {
        NEW_YEAR -> language.pick("New Year", "元旦", "元日")
        SPRING_FESTIVAL -> language.pick("Lunar New Year", "春節", "春節")
        PEACE_MEMORIAL -> language.pick("Peace Memorial Day", "和平紀念日", "和平記念日")
        QINGMING -> language.pick("Qingming", "清明連假", "清明節")
        LABOUR_DAY -> language.pick("Labour Day", "勞動節", "労働節")
        DRAGON_BOAT -> language.pick("Dragon Boat Festival", "端午節", "端午節")
        MID_AUTUMN -> language.pick("Mid-Autumn Festival", "中秋節", "中秋節")
        NATIONAL_DAY -> language.pick("National Day", "國慶日", "国慶日")
        TEACHERS_DAY -> language.pick("Teachers' Day", "教師節", "教師節")
        RETROCESSION_DAY -> language.pick("Retrocession Day", "光復節", "光復節")
        CONSTITUTION_DAY -> language.pick("Constitution Day", "行憲紀念日", "行憲記念日")
        CHRISTMAS -> language.pick("Christmas", "聖誕節", "クリスマス")
        EASTER -> language.pick("Easter", "復活節", "イースター")
        THANKSGIVING -> language.pick("Thanksgiving", "感恩節", "感謝祭")
        EID_FITR -> language.pick("Eid al-Fitr", "開齋節", "断食明け祭")
        EID_ADHA -> language.pick("Eid al-Adha", "宰牲節", "犠牲祭")
        DIWALI -> language.pick("Diwali", "排燈節", "ディワリ")
        CHUSEOK -> language.pick("Chuseok", "秋夕", "チュソク")
        GOLDEN_WEEK -> language.pick("Golden Week", "黃金週", "ゴールデンウィーク")
        SONGKRAN -> language.pick("Songkran", "潑水節", "ソンクラーン")
        MIDSUMMER -> language.pick("Midsummer", "仲夏節", "夏至祭")
    }
}

/** One of a country's holidays: the month and day it starts on, how many days it runs, its boost (‰). */
data class GameHoliday(val kind: HolidayKind, val month: Int, val day: Int, val days: Long, val boost: Long) {
    fun start(year: Long): Long = GameHolidayCalendar.day(year, month, day)
}

/** One year's run of a holiday: its first game day, the day after its last, and its boost (‰). */
data class HolidayRun(val holiday: GameHoliday, val start: Long, val end: Long, val boost: Long) {
    fun isActive(day: Long): Boolean = day in start until end
}

object GameHolidayCalendar {
    /** The real year of game year 0. */
    const val FIRST_REAL_YEAR: Long = 2026

    /** How many days before a holiday the panels announce it (iOS `GameWorld.holidayNotice`). */
    const val HOLIDAY_NOTICE: Long = 7

    private val epoch: Long = daysFromCivil(FIRST_REAL_YEAR, 1, 1)

    /** The countries this port carries, by ISO code (iOS `HolidayCalendar.countries`' rows). */
    val countries: Map<String, List<GameHoliday>> = mapOf(
        "TW" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1, 50),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 14, 9, 200),
            GameHoliday(HolidayKind.PEACE_MEMORIAL, 2, 28, 1, 50),
            GameHoliday(HolidayKind.QINGMING, 4, 3, 4, 50),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1, 80),
            GameHoliday(HolidayKind.DRAGON_BOAT, 6, 19, 1, 50),
            GameHoliday(HolidayKind.MID_AUTUMN, 9, 25, 1, 50),
            GameHoliday(HolidayKind.TEACHERS_DAY, 9, 28, 1, 50),
            GameHoliday(HolidayKind.NATIONAL_DAY, 10, 10, 1, 100),
            GameHoliday(HolidayKind.RETROCESSION_DAY, 10, 25, 1, 50),
            GameHoliday(HolidayKind.CONSTITUTION_DAY, 12, 25, 1, 50),
        ),
        "HK" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1, 50),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 17, 3, 200),
            GameHoliday(HolidayKind.QINGMING, 4, 5, 1, 50),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1, 80),
            GameHoliday(HolidayKind.DRAGON_BOAT, 6, 19, 1, 50),
            GameHoliday(HolidayKind.MID_AUTUMN, 9, 26, 1, 50),
            GameHoliday(HolidayKind.NATIONAL_DAY, 10, 1, 1, 100),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2, 100),
        ),
        "JP" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1, 50),
            GameHoliday(HolidayKind.GOLDEN_WEEK, 5, 2, 5, 100),
        ),
        "FI" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1, 50),
            GameHoliday(HolidayKind.EASTER, 4, 3, 4, 100),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1, 80),
            GameHoliday(HolidayKind.MIDSUMMER, 6, 19, 2, 100),
            GameHoliday(HolidayKind.NATIONAL_DAY, 12, 6, 1, 100),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 24, 3, 100),
        ),
    )

    // Calendar (GameCalendar.swift)

    fun isLeap(year: Long): Boolean {
        val real = FIRST_REAL_YEAR + year
        return real % 4 == 0L && (real % 100 != 0L || real % 400 == 0L)
    }

    fun daysInMonth(month: Int, year: Long): Int = when (month) {
        2 -> if (isLeap(year)) 29 else 28
        4, 6, 9, 11 -> 30
        else -> 31
    }

    /** The game day of day [day] of [month] of game year [year]; a day past the month's end runs on. */
    fun day(year: Long, month: Int, day: Int): Long =
        daysFromCivil(FIRST_REAL_YEAR + year, month.toLong(), 1) - epoch + day - 1

    fun dateOfDay(day: Long): GameCalendarDate {
        val (year, month, dayOfMonth) = civilFromDays(day + epoch)
        return GameCalendarDate(year - FIRST_REAL_YEAR, month.toInt(), dayOfMonth.toInt())
    }

    fun yearOfDay(day: Long): Long = dateOfDay(day).year

    /** The weekday of game day [day], 0 Sunday to 6 Saturday: day 0 is a Monday. */
    fun weekday(day: Long): Int = (((day + 1) % 7 + 7) % 7).toInt()

    fun isWeekend(day: Long): Boolean {
        val weekday = weekday(day)
        return weekday == 0 || weekday == 6
    }

    internal fun floorDivide(value: Long, divisor: Long): Long = Math.floorDiv(value, divisor)

    internal fun daysFromCivil(year: Long, month: Long, day: Long): Long {
        val y = if (month <= 2) year - 1 else year
        val era = floorDivide(y, 400)
        val yearOfEra = y - era * 400
        val shiftedMonth = (month + 9) % 12
        val dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        val dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    internal fun civilFromDays(days: Long): Triple<Long, Long, Long> {
        val z = days + 719_468
        val era = floorDivide(z, 146_097)
        val dayOfEra = z - era * 146_097
        val yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        val dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        val shiftedMonth = (5 * dayOfYear + 2) / 153
        val day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        val month = if (shiftedMonth < 10) shiftedMonth + 3 else shiftedMonth - 9
        val year = yearOfEra + era * 400
        return Triple(if (month <= 2) year + 1 else year, month, day)
    }

    // Holidays (Holidays.swift)

    /**
     * iOS `GameWorld.holidays(from:through:)` for a world whose disruptions
     * are `standard` in [country]: the runs on any day from [from] through
     * [through], by start, then by the country's order. Empty for a country
     * this port does not carry.
     */
    fun runs(country: String, from: Long, through: Long): List<HolidayRun> {
        val holidays = countries[country] ?: return emptyList()
        if (from > through) return emptyList()
        if (country == TaiwanHolidays.COUNTRY) return TaiwanHolidays.runs(from, through)
        val runs = ArrayList<HolidayRun>()
        for (holiday in holidays) {
            var year = yearOfDay(from) - 1
            var start = holiday.start(year)
            while (start <= through) {
                if (start + holiday.days > from) {
                    runs.add(HolidayRun(holiday, start, start + holiday.days, holiday.boost))
                }
                year += 1
                start = holiday.start(year)
            }
        }
        // Stable: equal starts keep the country's order.
        return runs.sortedBy { it.start }
    }

    /** iOS `GameWorld.holiday(onDay:)`: the run on [day] adding the most, the first of equals. */
    fun holiday(country: String, day: Long): HolidayRun? = runs(country, day, day).maxByOrNull { it.boost }
}

/** Taiwan's public holidays worked out for each game year (iOS `TaiwanHolidays`, decision 211). */
object TaiwanHolidays {
    const val COUNTRY = "TW"
    const val FIRST_GAME_YEAR: Long = 2026
    const val FIRST_TABLE_YEAR: Long = 2025
    const val CYCLE: Long = 19

    /** For each real year from 2025 to 2100: Lunar New Year, Qingming, Dragon Boat, Mid-Autumn (MMDD). */
    val lunarDates: List<IntArray> = listOf(
        intArrayOf(129, 404, 531, 1006), intArrayOf(217, 405, 619, 925), intArrayOf(206, 405, 609, 915),
        intArrayOf(126, 404, 528, 1003), intArrayOf(213, 404, 616, 922), intArrayOf(203, 405, 605, 912),
        intArrayOf(123, 405, 624, 1001), intArrayOf(211, 404, 612, 919), intArrayOf(131, 404, 601, 908),
        intArrayOf(219, 405, 620, 927), intArrayOf(208, 405, 610, 916), intArrayOf(128, 404, 530, 1004),
        intArrayOf(215, 404, 618, 924), intArrayOf(204, 405, 607, 913), intArrayOf(124, 405, 527, 1002),
        intArrayOf(212, 404, 614, 920), intArrayOf(201, 404, 603, 910), intArrayOf(122, 404, 622, 928),
        intArrayOf(210, 405, 611, 917), intArrayOf(130, 404, 531, 1005), intArrayOf(217, 404, 619, 925),
        intArrayOf(206, 404, 608, 915), intArrayOf(126, 405, 529, 1004), intArrayOf(214, 404, 615, 922),
        intArrayOf(202, 404, 604, 911), intArrayOf(123, 404, 623, 930), intArrayOf(211, 405, 613, 919),
        intArrayOf(201, 404, 601, 907), intArrayOf(219, 404, 620, 926), intArrayOf(208, 404, 610, 916),
        intArrayOf(128, 405, 530, 1005), intArrayOf(215, 404, 617, 924), intArrayOf(204, 404, 606, 913),
        intArrayOf(124, 404, 625, 1002), intArrayOf(212, 405, 614, 921), intArrayOf(202, 404, 603, 909),
        intArrayOf(121, 404, 622, 928), intArrayOf(209, 404, 611, 917), intArrayOf(129, 405, 601, 1006),
        intArrayOf(217, 404, 619, 925), intArrayOf(205, 404, 608, 915), intArrayOf(126, 404, 528, 1003),
        intArrayOf(214, 405, 616, 923), intArrayOf(203, 404, 604, 911), intArrayOf(123, 404, 623, 929),
        intArrayOf(211, 404, 613, 919), intArrayOf(131, 405, 602, 908), intArrayOf(219, 404, 620, 926),
        intArrayOf(207, 404, 610, 916), intArrayOf(127, 404, 530, 1005), intArrayOf(215, 404, 617, 924),
        intArrayOf(205, 404, 606, 912), intArrayOf(124, 404, 624, 1001), intArrayOf(212, 404, 614, 920),
        intArrayOf(202, 404, 604, 910), intArrayOf(122, 404, 622, 928), intArrayOf(209, 404, 611, 917),
        intArrayOf(129, 404, 601, 1006), intArrayOf(217, 404, 619, 926), intArrayOf(206, 404, 607, 914),
        intArrayOf(126, 404, 527, 1003), intArrayOf(214, 404, 615, 922), intArrayOf(203, 404, 605, 911),
        intArrayOf(124, 404, 623, 929), intArrayOf(210, 404, 613, 918), intArrayOf(130, 404, 602, 908),
        intArrayOf(218, 404, 621, 927), intArrayOf(207, 404, 609, 916), intArrayOf(127, 404, 529, 1005),
        intArrayOf(215, 404, 617, 924), intArrayOf(205, 404, 606, 913), intArrayOf(125, 404, 624, 930),
        intArrayOf(212, 404, 614, 920), intArrayOf(201, 404, 604, 909), intArrayOf(121, 404, 623, 929),
        intArrayOf(209, 405, 612, 918),
    )

    /** The lunar dates of real year [year], from the table or the year a multiple of 19 years away inside it. */
    fun lunarDates(realYear: Long): List<Int> {
        val last = FIRST_TABLE_YEAR + lunarDates.size - 1
        var inside = realYear
        if (inside > last) {
            inside -= (inside - last + CYCLE - 1) / CYCLE * CYCLE
        } else if (inside < FIRST_TABLE_YEAR) {
            inside += (FIRST_TABLE_YEAR - inside + CYCLE - 1) / CYCLE * CYCLE
        }
        return lunarDates[(inside - FIRST_TABLE_YEAR).toInt()].toList()
    }

    /** The days holidays are counted on (iOS `TaiwanHolidays.Week`); [GAME] is the game's. */
    class Week(val day: (mmdd: Int, year: Long) -> Long, val weekday: (day: Long) -> Int) {
        fun isWeekend(day: Long): Boolean {
            val w = weekday(day)
            return w == 0 || w == 6
        }

        companion object {
            val GAME = Week(
                day = { mmdd, year -> GameHolidayCalendar.day(year, mmdd / 100, mmdd % 100) },
                weekday = { GameHolidayCalendar.weekday(it) },
            )
        }
    }

    fun day(mmdd: Int, year: Long): Long = Week.GAME.day(mmdd, year)

    /** Year [year]'s days off (game year 0 is 2026), each with its holiday, on [week]. */
    fun daysOff(year: Long, week: Week = Week.GAME): List<Pair<Long, HolidayKind>> {
        val lunar = lunarDates(FIRST_GAME_YEAR + year)
        val off = ArrayList<Pair<Long, HolidayKind>>()
        val taken = HashSet<Long>()
        fun isFree(day: Long) = !week.isWeekend(day) && day !in taken
        fun take(day: Long, kind: HolidayKind) {
            off.add(day to kind)
            taken.add(day)
        }
        val qingming = lunar[1]
        var children = 404
        if (qingming == 404) {
            children = if (week.weekday(week.day(404, year)) == 4) 405 else 403
        }
        val dates = listOf(
            101 to HolidayKind.NEW_YEAR, 228 to HolidayKind.PEACE_MEMORIAL, children to HolidayKind.QINGMING,
            qingming to HolidayKind.QINGMING, 501 to HolidayKind.LABOUR_DAY, lunar[2] to HolidayKind.DRAGON_BOAT,
            lunar[3] to HolidayKind.MID_AUTUMN, 928 to HolidayKind.TEACHERS_DAY, 1010 to HolidayKind.NATIONAL_DAY,
            1025 to HolidayKind.RETROCESSION_DAY, 1225 to HolidayKind.CONSTITUTION_DAY,
        )
        val single = dates.map { week.day(it.first, year) to it.second }.sortedBy { it.first }
        val newYear = week.day(lunar[0], year)
        val spring = (newYear - 2)..(newYear + 2)
        for (day in spring) take(day, HolidayKind.SPRING_FESTIVAL)
        for ((day, kind) in single) {
            if (!week.isWeekend(day) && day !in taken) take(day, kind)
        }
        var madeUp = newYear + 3
        for (day in spring) {
            if (!week.isWeekend(day)) continue
            while (!isFree(madeUp)) madeUp += 1
            take(madeUp, HolidayKind.SPRING_FESTIVAL)
        }
        val madeUpFor = HashSet<Long>()
        for ((day, kind) in single) {
            if (!week.isWeekend(day) || !madeUpFor.add(day)) continue
            val step = if (week.weekday(day) == 6) -1L else 1L
            var d = day + step
            while (!isFree(d)) d += step
            take(d, kind)
        }
        return off.sortedBy { it.first }
    }

    /** The runs of days off on any day from [first] through [last], by start, at the standard level. */
    fun runs(first: Long, last: Long): List<HolidayRun> {
        val margin = 31L
        val low = first - margin
        val high = last + margin
        val off = HashMap<Long, HolidayKind>()
        for (gameYear in GameHolidayCalendar.yearOfDay(low)..GameHolidayCalendar.yearOfDay(high)) {
            for ((day, kind) in daysOff(gameYear)) {
                val existing = off[day]
                if (existing == null || boost(existing) < boost(kind)) off[day] = kind
            }
        }
        val runs = ArrayList<HolidayRun>()
        var day = low
        while (day <= high) {
            if (off[day] == null && !GameHolidayCalendar.isWeekend(day)) {
                day += 1
                continue
            }
            val start = day
            var kind: HolidayKind? = null
            while (day <= high && (off[day] != null || GameHolidayCalendar.isWeekend(day))) {
                val today = off[day]
                if (today != null && (kind == null || boost(kind) < boost(today))) kind = today
                day += 1
            }
            if (kind != null && day > first && start <= last) {
                val date = GameHolidayCalendar.dateOfDay(start)
                val base = boost(kind)
                runs.add(HolidayRun(GameHoliday(kind, date.month, date.day, day - start, base), start, day, base))
            }
        }
        return runs
    }

    /** What [kind] adds to demand at the standard level: its row's in the TW table. */
    fun boost(kind: HolidayKind): Long =
        GameHolidayCalendar.countries[COUNTRY]?.firstOrNull { it.kind == kind }?.boost ?: 0
}
