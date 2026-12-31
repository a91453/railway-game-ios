package io.github.a91453.railwaygame

/*
 * Decision 2149 (iOS decisions 154, 162, 208, 211, 1003 and 1107): public
 * holidays across all 25 ISO 3166 countries in GameCore's
 * `Passenger/Holidays.swift`, how strongly disruptions bite (`light` halves
 * each boost rounded down, `standard` keeps it whole), the world's
 * `Disruptions` value with JSON validation, and the network holiday queries.
 *
 * Pure values and whole numbers only: reuses [HolidayKind], [GameHoliday],
 * [HolidayRun], [GameHolidayCalendar], [GameTime] and [MultiRegionJson]
 * already in this package. GameCore stays the one authority for a world's
 * holidays; nothing in the app reads this engine yet. Where Swift's 64-bit
 * signed arithmetic traps on overflow, this throws [ArithmeticException].
 * Change iOS first: the unit tests read the Swift source directly and lock
 * its contents.
 */

/** How strongly disruptions bite (iOS `DisruptionLevel`, decision 154). */
internal enum class HolidayDisruptionLevel(override val rawValue: String) : MultiRegionRawValue {
    /** Gentler: a holiday raises demand by half its boost (truncated toward zero). */
    LIGHT("light"),

    /** A holiday raises demand by its whole boost. */
    STANDARD("standard"),
    ;

    /** What [boost] thousandths of a holiday add at this level. */
    fun scaled(boost: Long): Long = if (this == STANDARD) boost else boost / 2L

    companion object {
        fun of(rawValue: String): HolidayDisruptionLevel? = entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(json: JsonValue): HolidayDisruptionLevel = MultiRegionJson.asEnum(json)
    }
}

/**
 * A world's disruptions (iOS `Disruptions`, decisions 154 and 162): the ISO
 * 3166 country whose holidays it keeps, how strongly they bite, and an
 * optional seed for weather, typhoons and fuel price (`null` for holidays
 * alone).
 */
@ConsistentCopyVisibility
internal data class HolidayDisruptions private constructor(
    /** An ISO 3166 code of [HolidaysEngine.countries]. */
    val country: String,
    val level: HolidayDisruptionLevel,
    /** Seed for weather, typhoons and fuel price (`UInt32?` in Swift), or `null` for holidays alone. */
    val seed: UInt? = null,
) : MultiRegionEncodable {
    /** The country's holiday rows. */
    val holidays: List<GameHoliday>
        get() = HolidaysEngine.countries[country].orEmpty()

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "country" to MultiRegionJson.text(country),
        "level" to level.toJson(),
        "seed" to seed?.let { MultiRegionJson.number(it.toLong()) },
    )

    companion object {
        private const val UINT32_MAX_LONG: Long = 0xFFFF_FFFFL

        /**
         * Disruptions at [level] with [country]'s holidays and optional [seed];
         * `null` for a country [HolidaysEngine.countries] does not know.
         */
        fun create(level: HolidayDisruptionLevel, country: String, seed: UInt? = null): HolidayDisruptions? {
            if (country !in HolidaysEngine.countries) return null
            return HolidayDisruptions(country = country, level = level, seed = seed)
        }

        /**
         * Decodes `{"country", "level", "seed"?}`, rejecting an unknown country
         * or a `seed` outside `UInt32` (0..4,294,967,295). A save without
         * `"seed"` (or with `"seed": null`) has holidays alone.
         */
        fun fromJson(json: JsonValue): HolidayDisruptions {
            val members = MultiRegionJsonObject(json)
            val country = members.text("country")
            val level = members.enum<HolidayDisruptionLevel>("level")
            val seed = members.optional("seed")?.let { value ->
                val raw = MultiRegionJson.asLong(value)
                if (raw !in 0L..UINT32_MAX_LONG) {
                    throw MultiRegionDecodingException("\"seed\" is outside UInt32 range: $raw.")
                }
                raw.toUInt()
            }
            return create(level = level, country = country, seed = seed)
                ?: throw MultiRegionDecodingException("No holidays are known for $country.")
        }
    }
}

/** Result of `GameWorld.setDisruptions(_:)`: the new value and whether the passenger plan cache resets. */
internal data class HolidayDisruptionsChange(
    val disruptions: HolidayDisruptions?,
    val invalidatesPassengerPlan: Boolean,
)

/**
 * Pure 1:1 port of GameCore's `Passenger/Holidays.swift`: all 25 countries'
 * public holidays, `Disruptions` transitions, holiday run queries and daily
 * demand multiplier.
 */
internal object HolidaysEngine {
    /** The country of a blank map and of a real-world map whose country is not listed: Taiwan. */
    const val HOME: String = "TW"

    /** Base multiplier in thousandths when no holiday is active. */
    const val MULTIPLIER_BASE: Long = 1_000L

    private val rawValueByKind: Map<HolidayKind, String> = mapOf(
        HolidayKind.NEW_YEAR to "newYear",
        HolidayKind.SPRING_FESTIVAL to "springFestival",
        HolidayKind.PEACE_MEMORIAL to "peaceMemorial",
        HolidayKind.QINGMING to "qingming",
        HolidayKind.LABOUR_DAY to "labourDay",
        HolidayKind.DRAGON_BOAT to "dragonBoat",
        HolidayKind.MID_AUTUMN to "midAutumn",
        HolidayKind.NATIONAL_DAY to "nationalDay",
        HolidayKind.TEACHERS_DAY to "teachersDay",
        HolidayKind.RETROCESSION_DAY to "retrocessionDay",
        HolidayKind.CONSTITUTION_DAY to "constitutionDay",
        HolidayKind.CHRISTMAS to "christmas",
        HolidayKind.EASTER to "easter",
        HolidayKind.THANKSGIVING to "thanksgiving",
        HolidayKind.EID_FITR to "eidFitr",
        HolidayKind.EID_ADHA to "eidAdha",
        HolidayKind.DIWALI to "diwali",
        HolidayKind.CHUSEOK to "chuseok",
        HolidayKind.GOLDEN_WEEK to "goldenWeek",
        HolidayKind.SONGKRAN to "songkran",
        HolidayKind.MIDSUMMER to "midsummer",
    )

    private val kindByRawValue: Map<String, HolidayKind> =
        rawValueByKind.entries.associate { (kind, raw) -> raw to kind }

    /** All 25 countries' holiday rows, by ISO 3166 code (iOS `HolidayCalendar.countries`). */
    val countries: Map<String, List<GameHoliday>> = mapOf(
        // Taiwan's days as in 2026; each year's are worked out instead
        // (`TaiwanHolidaysEngine`, decision 211), taking names and boosts from here.
        "TW" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 14, 9L, 200L),
            GameHoliday(HolidayKind.PEACE_MEMORIAL, 2, 28, 1L, 50L),
            GameHoliday(HolidayKind.QINGMING, 4, 3, 4L, 50L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.DRAGON_BOAT, 6, 19, 1L, 50L),
            GameHoliday(HolidayKind.MID_AUTUMN, 9, 25, 1L, 50L),
            GameHoliday(HolidayKind.TEACHERS_DAY, 9, 28, 1L, 50L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 10, 10, 1L, 100L),
            GameHoliday(HolidayKind.RETROCESSION_DAY, 10, 25, 1L, 50L),
            GameHoliday(HolidayKind.CONSTITUTION_DAY, 12, 25, 1L, 50L),
        ),
        "CN" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 3L, 50L),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 15, 9L, 200L),
            GameHoliday(HolidayKind.QINGMING, 4, 4, 3L, 50L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 5L, 100L),
            GameHoliday(HolidayKind.DRAGON_BOAT, 6, 19, 3L, 50L),
            GameHoliday(HolidayKind.MID_AUTUMN, 9, 25, 3L, 50L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 10, 1, 7L, 100L),
        ),
        "HK" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 17, 3L, 200L),
            GameHoliday(HolidayKind.QINGMING, 4, 5, 1L, 50L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.DRAGON_BOAT, 6, 19, 1L, 50L),
            GameHoliday(HolidayKind.MID_AUTUMN, 9, 26, 1L, 50L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 10, 1, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        "SG" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 17, 2L, 200L),
            GameHoliday(HolidayKind.EID_FITR, 3, 21, 1L, 200L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.EID_ADHA, 5, 27, 1L, 200L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 8, 9, 1L, 100L),
            GameHoliday(HolidayKind.DIWALI, 11, 8, 2L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
        "KR" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 16, 3L, 200L),
            GameHoliday(HolidayKind.CHUSEOK, 9, 24, 3L, 200L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 10, 3, 1L, 100L),
        ),
        "JP" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.GOLDEN_WEEK, 5, 2, 5L, 100L),
        ),
        "US" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 7, 4, 1L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 9, 7, 1L, 80L),
            GameHoliday(HolidayKind.THANKSGIVING, 11, 26, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
        "CA" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 7, 1, 1L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 9, 7, 1L, 80L),
            GameHoliday(HolidayKind.THANKSGIVING, 10, 12, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        "GB" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EASTER, 4, 5, 2L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        // Decision 1003: Finland's days as in 2026.
        "FI" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EASTER, 4, 3, 4L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.MIDSUMMER, 6, 19, 2L, 100L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 12, 6, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 24, 3L, 100L),
        ),
        "FR" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EASTER, 4, 6, 1L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 7, 14, 1L, 50L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
        "AU" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 1, 26, 1L, 100L),
            GameHoliday(HolidayKind.EASTER, 4, 5, 2L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        "SA" to listOf(
            GameHoliday(HolidayKind.EID_FITR, 3, 20, 4L, 200L),
            GameHoliday(HolidayKind.EID_ADHA, 5, 26, 4L, 200L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 9, 23, 1L, 100L),
        ),
        "AE" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EID_FITR, 3, 20, 4L, 200L),
            GameHoliday(HolidayKind.EID_ADHA, 5, 26, 4L, 200L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 12, 2, 2L, 100L),
        ),
        "VN" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 4L, 50L),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 14, 9L, 200L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 8, 29, 5L, 100L),
        ),
        "ID" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.SPRING_FESTIVAL, 2, 17, 1L, 100L),
            GameHoliday(HolidayKind.EID_FITR, 3, 20, 2L, 200L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.EID_ADHA, 5, 27, 1L, 100L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 8, 17, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
        "IN" to listOf(
            GameHoliday(HolidayKind.EID_FITR, 3, 21, 1L, 100L),
            GameHoliday(HolidayKind.EID_ADHA, 5, 27, 1L, 100L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 8, 15, 1L, 100L),
            GameHoliday(HolidayKind.DIWALI, 11, 8, 1L, 150L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
        "TH" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.SONGKRAN, 4, 13, 3L, 200L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
        ),
        "DE" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EASTER, 4, 5, 2L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 10, 3, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        "NL" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EASTER, 4, 5, 2L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        "PL" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EASTER, 4, 5, 2L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 11, 11, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        "NZ" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 2L, 80L),
            GameHoliday(HolidayKind.EASTER, 4, 5, 2L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 10, 26, 1L, 80L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 2L, 100L),
        ),
        "BR" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 9, 7, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
        "MX" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.NATIONAL_DAY, 9, 16, 1L, 100L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
        "ZA" to listOf(
            GameHoliday(HolidayKind.NEW_YEAR, 1, 1, 1L, 50L),
            GameHoliday(HolidayKind.EASTER, 4, 5, 2L, 100L),
            GameHoliday(HolidayKind.LABOUR_DAY, 5, 1, 1L, 80L),
            GameHoliday(HolidayKind.CHRISTMAS, 12, 25, 1L, 100L),
        ),
    )

    /** Swift `HolidayKind.rawValue`. */
    fun rawValue(kind: HolidayKind): String = rawValueByKind.getValue(kind)

    /** Resolves a Swift `HolidayKind.rawValue`, or `null` when unknown. */
    fun holidayKindFromRaw(rawValue: String): HolidayKind? = kindByRawValue[rawValue]

    fun holidayKindToJson(kind: HolidayKind): JsonValue = MultiRegionJson.text(rawValue(kind))

    fun holidayKindFromJson(json: JsonValue): HolidayKind {
        val raw = MultiRegionJson.asText(json)
        return holidayKindFromRaw(raw) ?: throw MultiRegionDecodingException("\"$raw\" is not a HolidayKind.")
    }

    /** The day of a common year (365 days, as game year 0, 2026) [holiday] starts on (iOS `Holiday.dayOfYear`). */
    fun dayOfYear(holiday: GameHoliday): Long = GameHolidayCalendar.day(0L, holiday.month, holiday.day)

    /** The game day of [time] (`GameWorld.dayIndex(of:)`). */
    fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    /**
     * Turns disruptions on with [next], or off with `null` (iOS `GameWorld.setDisruptions(_:)`).
     * Resets the passenger plan cache only when the value actually changes.
     */
    fun setDisruptions(current: HolidayDisruptions?, next: HolidayDisruptions?): HolidayDisruptionsChange =
        if (current == next) {
            HolidayDisruptionsChange(current, invalidatesPassengerPlan = false)
        } else {
            HolidayDisruptionsChange(next, invalidatesPassengerPlan = true)
        }

    /**
     * The runs of the world's holidays that are on any day from [from] through
     * [through], by start, then by the country's order (iOS `GameWorld.holidays(from:through:)`).
     */
    fun holidays(disruptions: HolidayDisruptions?, from: Long, through: Long): List<HolidayRun> {
        if (disruptions == null || from > through) return emptyList()
        // Taiwan's move from year to year (decision 211).
        if (disruptions.country == TaiwanHolidaysEngine.COUNTRY) {
            return TaiwanHolidaysEngine.runs(from = from, through = through, level = disruptions.level)
        }
        val runs = ArrayList<HolidayRun>()
        for (holiday in disruptions.holidays) {
            // The run of the year before `from`'s, which may reach into it,
            // and every later one that starts by `through`.
            var year = Math.subtractExact(GameHolidayCalendar.yearOfDay(from), 1L)
            var start = holiday.start(year)
            while (start <= through) {
                val end = Math.addExact(start, holiday.days)
                if (end > from) {
                    runs.add(HolidayRun(holiday, start, end, disruptions.level.scaled(holiday.boost)))
                }
                year = Math.addExact(year, 1L)
                start = holiday.start(year)
            }
        }
        return runs.withIndex()
            .sortedWith(compareBy({ it.value.start }, { it.index }))
            .map { it.value }
    }

    /**
     * The holiday running on game day [onDay], or `null`: the one adding the
     * most to demand, the first of [holidays] when two add as much
     * (iOS `GameWorld.holiday(onDay:)`).
     */
    fun holiday(disruptions: HolidayDisruptions?, onDay: Long): HolidayRun? =
        holidays(disruptions, from = onDay, through = onDay).maxByOrNull { it.boost }

    /**
     * How much the whole network's demand is raised on [onDay], in thousandths
     * of its own: 1,000, or 1,000 plus today's holiday's boost.
     */
    fun holidayMultiplier(disruptions: HolidayDisruptions?, onDay: Long): Long =
        Math.addExact(MULTIPLIER_BASE, holiday(disruptions, onDay)?.boost ?: 0L)

    /**
     * How much the whole network's demand is raised at [now], in thousandths
     * of its own (iOS `GameWorld.holidayMultiplier`).
     */
    fun holidayMultiplier(disruptions: HolidayDisruptions?, now: GameTime): Long =
        holidayMultiplier(disruptions, dayIndex(now))
}
