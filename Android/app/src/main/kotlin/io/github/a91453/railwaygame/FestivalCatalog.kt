package io.github.a91453.railwaygame

/*
 * Decision 2126: the Android copy of iOS's `FestivalCatalog.swift` (decision
 * 576): where Taiwan's named festivals are held on a real-world map, what
 * they are called and when their crowds come. Three of the four places are
 * sights of iOS's `AttractionCatalog` (OpenStreetMap, ODbL 1.0); Dajia
 * Riverside Park's coordinates were read off the map by eye: UNVERIFIED.
 *
 * With it, what the text needs of GameCore's `TaiwanFestivals.swift`: each
 * festival's days, notice, hours and dates. How much a festival raises a
 * station's demand is GameCore's and is not here.
 */

/** A named festival of Taiwan (iOS `FestivalKind`). */
internal enum class FestivalKind(
    val rawValue: String,
    /** How many days it runs. */
    val days: Long,
    /** How many days before it starts it is announced. */
    val notice: Long,
    /** The hours of the day it draws its crowd: the first hour until the hour after the last. */
    val firstHour: Int,
    val endHour: Int,
) {
    /** The Dajia Mazu pilgrimage, from the first day of the third lunar month. */
    MAZU_PROCESSION("mazuProcession", days = 9, notice = 14, firstHour = 0, endHour = 24),

    /** The Lantern Festival, the 15th of the first lunar month, and Pingxi's sky lanterns. */
    LANTERN_FESTIVAL("lanternFestival", days = 3, notice = 7, firstHour = 17, endHour = 23),

    /** New Year's Eve at Taipei 101. */
    NEW_YEARS_EVE("newYearsEve", days = 1, notice = 5, firstHour = 20, endHour = 24),

    /** The Mid-Autumn Festival, the 15th of the eighth lunar month: the barbecues by the river. */
    MID_AUTUMN("midAutumn", days = 1, notice = 3, firstHour = 17, endHour = 23),
    ;

    /** Whether its crowd comes all day. */
    val isAllDay: Boolean get() = firstHour == 0 && endHour == 24

    /** The festival's name. */
    fun title(language: AdvisorLanguage): String = when (this) {
        MAZU_PROCESSION -> language.pick("Dajia Mazu Pilgrimage", "大甲媽祖遶境", "大甲媽祖巡礼")
        LANTERN_FESTIVAL -> language.pick("Lantern Festival", "元宵燈會", "元宵節ランタン祭り")
        NEW_YEARS_EVE -> language.pick("New Year's Eve countdown", "跨年晚會", "年越しカウントダウン")
        MID_AUTUMN -> language.pick("Mid-Autumn moon viewing", "中秋賞月烤肉", "中秋の月見")
    }

    /** When in the day the crowd comes: empty for all day. The English begins with a space, as it follows a sentence. */
    fun hoursText(language: AdvisorLanguage): String {
        if (isAllDay) return ""
        return language.pick(
            " It draws crowds from $firstHour:00 to $endHour:00.",
            "人潮多在 $firstHour:00 到 $endHour:00。",
            "$firstHour:00〜$endHour:00に人出が多くなります。",
        )
    }

    /** Its first day in game year [year] (game year 0 is 2026, day 0 its first day). */
    fun start(year: Long): Long {
        val real = TaiwanHolidays.FIRST_GAME_YEAR + year
        val monthAndDay = when (this) {
            MAZU_PROCESSION -> lunarDates(real).second
            LANTERN_FESTIVAL -> lunarDates(real).first
            NEW_YEARS_EVE -> 1_231
            MID_AUTUMN -> TaiwanHolidays.lunarDates(real)[3]
        }
        return TaiwanHolidays.day(monthAndDay, year)
    }

    /** Whether it starts on game day [day]. */
    fun startsOn(day: Long): Boolean = start(GameHolidayCalendar.yearOfDay(day)) == day

    companion object {
        /**
         * For each real year from 2025 to 2100, the month and day (MMDD) of
         * the Lantern Festival and of the first day of the third lunar month.
         */
        val lunarDates: List<Pair<Int, Int>> = listOf(
            212 to 329, 303 to 417, 220 to 407, 209 to 326, 227 to 414, 217 to 403, 206 to 323, 225 to 410,
            214 to 331, 305 to 419, 222 to 408, 211 to 328, 301 to 416, 218 to 405, 207 to 325, 226 to 411,
            215 to 401, 205 to 420, 224 to 410, 213 to 329, 303 to 417, 220 to 406, 209 to 326, 228 to 413,
            216 to 402, 206 to 323, 225 to 411, 215 to 331, 305 to 419, 222 to 408, 211 to 328, 229 to 415,
            218 to 404, 207 to 324, 226 to 412, 216 to 401, 204 to 322, 223 to 410, 212 to 330, 302 to 417,
            219 to 406, 209 to 326, 228 to 414, 217 to 402, 206 to 323, 225 to 411, 214 to 331, 304 to 418,
            221 to 407, 210 to 327, 301 to 415, 219 to 404, 207 to 324, 226 to 412, 216 to 402, 205 to 321,
            223 to 409, 212 to 329, 303 to 417, 220 to 405, 209 to 326, 228 to 414, 217 to 403, 207 to 323,
            224 to 411, 213 to 331, 304 to 419, 221 to 407, 210 to 327, 301 to 415, 219 to 405, 208 to 324,
            226 to 412, 215 to 402, 204 to 420, 223 to 410,
        )

        /** The lunar dates of real year [realYear], from the table or the year a multiple of 19 years away inside it. */
        fun lunarDates(realYear: Long): Pair<Int, Int> {
            val first = TaiwanHolidays.FIRST_TABLE_YEAR
            val last = first + lunarDates.size - 1
            val cycle = TaiwanHolidays.CYCLE
            var inside = realYear
            if (inside > last) {
                inside -= (inside - last + cycle - 1) / cycle * cycle
            } else if (inside < first) {
                inside += (first - inside + cycle - 1) / cycle * cycle
            }
            return lunarDates[(inside - first).toInt()]
        }
    }
}

/** Where a festival is held on the map (iOS `FestivalSite`). */
internal data class FestivalSite(val kind: FestivalKind, val point: CatalogPlanPoint)

internal object FestivalCatalog {
    /** One festival's place: its sight's key in [spots], or its own degrees. */
    data class Place(val kind: FestivalKind, val spot: String?, val latitude: Double, val longitude: Double)

    /** A sight a festival is held at: its row of iOS's `AttractionCatalog`. */
    data class Spot(val id: String, val name: String, val englishName: String, val latitude: Double, val longitude: Double)

    val spots: List<Spot> = listOf(
        Spot("p01", "平溪天燈", "Pingxi Sky Lanterns", 25.04266, 121.77678),
        Spot("t001", "台北101", "Taipei 101", 25.03393, 121.56461),
        Spot("t062", "大甲鎮瀾宮", "Dajia Jenn Lann Temple", 24.34527, 120.62346),
    )

    val places: List<Place> = listOf(
        Place(FestivalKind.MAZU_PROCESSION, "t062", 0.0, 0.0),
        Place(FestivalKind.LANTERN_FESTIVAL, "p01", 0.0, 0.0),
        Place(FestivalKind.NEW_YEARS_EVE, "t001", 0.0, 0.0),
        Place(FestivalKind.MID_AUTUMN, null, 25.0736, 121.5353),
    )

    /** The places that lie inside [frame]'s world. */
    fun sites(frame: CatalogWorldFrame): List<FestivalSite> = places.mapNotNull { place ->
        val spot = spots.firstOrNull { it.id == place.spot }
        val position = frame.worldPosition(spot?.latitude ?: place.latitude, spot?.longitude ?: place.longitude)
        if (frame.bounds.contains(position.x, position.y)) FestivalSite(place.kind, position.plan) else null
    }
}
