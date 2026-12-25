package io.github.a91453.railwaygame

/*
 * Decision 2157 (iOS decisions 34, 68, 91, 168 and 319): what kind of place a
 * station serves, how many trips start there a day, and how they spread over
 * the hours and the week. A 1:1 port of GameCore's
 * `Passenger/StationDemand.swift`.
 *
 * Pure values, whole numbers only; the hourly shapes are thousandths. GameCore
 * stays the one authority, and nothing in the app reads this yet. The kind is
 * [SubsidiaryDemandKind], already the port of iOS's `StationDemandKind`. Where
 * Swift traps on overflow this throws an [ArithmeticException]. Change iOS
 * first: the tests read the Swift source.
 */

/** How many trips start at a station each day, and what kind of place it serves (iOS `StationDemand`). */
internal data class StationDemand(
    val kind: SubsidiaryDemandKind,
    /** Trips that start at the station each day, 0 to [MAXIMUM_DAILY_TRIPS]. */
    val dailyTrips: Long,
    /** The people of a high-speed station's hinterland, 0 to [MAXIMUM_HINTERLAND]; 0 for any other. */
    val hinterland: Long = 0L,
    /**
     * How much a home rather than a workplace it is, 0 to 1000 thousandths, for
     * tidal demand; `null` follows its kind.
     */
    val homeShare: Long? = null,
) : MultiRegionEncodable {
    val isValid: Boolean
        get() = dailyTrips in 0L..MAXIMUM_DAILY_TRIPS && hinterland in 0L..MAXIMUM_HINTERLAND &&
            (homeShare == null || homeShare in 0L..1_000L)

    /** The home share tidal demand uses, or `null` for a kind that keeps its own hours. */
    val tidalHomeShare: Long?
        get() = homeShare ?: when (kind) {
            SubsidiaryDemandKind.RESIDENTIAL -> 1_000L
            SubsidiaryDemandKind.OFFICE -> 0L
            SubsidiaryDemandKind.SHOPPING, SubsidiaryDemandKind.SCENIC, SubsidiaryDemandKind.CIVIC -> null
        }

    /** How strongly trips leave the station in each hour of the day, in thousandths. */
    fun departureShape(tidal: Boolean): List<Long> {
        val home = tidalHomeShare.takeIf { tidal } ?: return StationDemandEngine.departureShape(kind)
        return StationDemandEngine.blend(StationDemandEngine.TIDAL_MORNING, StationDemandEngine.TIDAL_EVENING, home)
    }

    /** How strongly trips arrive in each hour: [departureShape] with the morning and evening swapped. */
    fun arrivalShape(tidal: Boolean): List<Long> {
        val home = tidalHomeShare.takeIf { tidal } ?: return StationDemandEngine.arrivalShape(kind)
        return StationDemandEngine.blend(StationDemandEngine.TIDAL_EVENING, StationDemandEngine.TIDAL_MORNING, home)
    }

    /** The station's trips on game day [day]. */
    fun trips(day: Long): Long = StationDemandEngine.trips(dailyTrips, day)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to kind.toJson(),
        "dailyTrips" to MultiRegionJson.number(dailyTrips),
        "hinterland" to hinterland.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "homeShare" to homeShare?.let(MultiRegionJson::number),
    )

    companion object {
        /** The most trips a day a station can start. */
        const val MAXIMUM_DAILY_TRIPS: Long = 1_000_000L

        /** The most people a hinterland can have. */
        const val MAXIMUM_HINTERLAND: Long = 100_000_000L

        /** Reads a demand: no `hinterland` is 0, no `homeShare` follows the kind, and a number out of range is refused. */
        fun fromJson(json: JsonValue): StationDemand {
            val members = MultiRegionJsonObject(json)
            val demand = StationDemand(
                kind = members.enum("kind"),
                dailyTrips = members.long("dailyTrips"),
                hinterland = members.optional("hinterland")?.let(MultiRegionJson::asLong) ?: 0L,
                homeShare = members.optional("homeShare")?.let(MultiRegionJson::asLong),
            )
            if (demand.dailyTrips !in 0L..MAXIMUM_DAILY_TRIPS) {
                throw MultiRegionDecodingException("A station starts 0 to $MAXIMUM_DAILY_TRIPS trips a day.")
            }
            if (demand.hinterland !in 0L..MAXIMUM_HINTERLAND) {
                throw MultiRegionDecodingException("A hinterland has 0 to $MAXIMUM_HINTERLAND people.")
            }
            if (!demand.isValid) throw MultiRegionDecodingException("A home share is 0 to 1000 thousandths.")
            return demand
        }
    }
}

/** The hours and the week of `StationDemand.swift`: 24 thousandths a table, midnight first. */
internal object StationDemandEngine {
    // region A kind's hours, each with a day's mean of 1000

    val MORNING_PEAK: List<Long> = listOf(
        933, 933, 933, 933, 934, 951, 1056, 1316, 1492, 1316, 1056, 951,
        934, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933,
    )
    val EVENING_PEAK: List<Long> = listOf(
        933, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933,
        933, 933, 934, 951, 1056, 1316, 1492, 1316, 1056, 951, 934, 933,
    )

    /** When a home's trips leave with tidal demand, and a workplace's arrive. */
    val TIDAL_MORNING: List<Long> = listOf(
        1008, 1008, 1008, 1008, 1008, 1010, 1092, 1885, 2923, 1885, 1092, 1008,
        999, 973, 899, 746, 519, 296, 202, 296, 519, 746, 899, 973,
    )

    /** When a home's trips come back with tidal demand, and a workplace's leave. */
    val TIDAL_EVENING: List<Long> = listOf(
        752, 752, 752, 752, 752, 752, 726, 477, 150, 477, 726, 755,
        768, 815, 946, 1217, 1620, 2014, 2182, 2014, 1620, 1217, 946, 815,
    )
    val SHOPPING_DEPARTURES: List<Long> = listOf(
        834, 834, 834, 834, 834, 835, 836, 839, 850, 874, 922, 995,
        1082, 1157, 1193, 1191, 1186, 1220, 1279, 1291, 1207, 1064, 940, 870,
    )
    val SHOPPING_ARRIVALS: List<Long> = listOf(
        834, 834, 834, 834, 834, 835, 839, 849, 874, 921, 994, 1082,
        1157, 1193, 1190, 1185, 1219, 1279, 1291, 1207, 1064, 939, 870, 843,
    )
    val CIVIC_ARRIVALS: List<Long> = listOf(
        933, 933, 933, 934, 951, 1056, 1316, 1492, 1316, 1056, 951, 934,
        933, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933,
    )
    val CIVIC_DEPARTURES: List<Long> = listOf(
        933, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933, 933,
        934, 951, 1056, 1316, 1492, 1316, 1056, 951, 934, 933, 933, 933,
    )
    val SCENIC_DEPARTURES: List<Long> = listOf(
        859, 859, 859, 859, 859, 859, 859, 859, 859, 861, 870, 897,
        964, 1091, 1268, 1434, 1503, 1434, 1268, 1091, 964, 897, 870, 861,
    )
    val SCENIC_ARRIVALS: List<Long> = listOf(
        859, 859, 859, 859, 861, 870, 897, 964, 1091, 1268, 1434, 1503,
        1434, 1268, 1091, 964, 897, 870, 861, 859, 859, 859, 859, 859,
    )

    /** How strongly trips leave a station of [kind] in each hour (iOS `StationDemandKind.departureShape`). */
    fun departureShape(kind: SubsidiaryDemandKind): List<Long> = when (kind) {
        SubsidiaryDemandKind.RESIDENTIAL -> MORNING_PEAK
        SubsidiaryDemandKind.OFFICE -> EVENING_PEAK
        SubsidiaryDemandKind.SHOPPING -> SHOPPING_DEPARTURES
        SubsidiaryDemandKind.SCENIC -> SCENIC_DEPARTURES
        SubsidiaryDemandKind.CIVIC -> CIVIC_DEPARTURES
    }

    /** How strongly trips arrive at a station of [kind] in each hour (iOS `StationDemandKind.arrivalShape`). */
    fun arrivalShape(kind: SubsidiaryDemandKind): List<Long> = when (kind) {
        SubsidiaryDemandKind.RESIDENTIAL -> EVENING_PEAK
        SubsidiaryDemandKind.OFFICE -> MORNING_PEAK
        SubsidiaryDemandKind.SHOPPING -> SHOPPING_ARRIVALS
        SubsidiaryDemandKind.SCENIC -> SCENIC_ARRIVALS
        SubsidiaryDemandKind.CIVIC -> CIVIC_ARRIVALS
    }

    /** [home] thousandths of [first] and the rest of [second], rounded half up. */
    fun blend(first: List<Long>, second: List<Long>, home: Long): List<Long> {
        val rest = Math.subtractExact(1_000L, home)
        return first.zip(second) { a, b ->
            Math.addExact(Math.addExact(Math.multiplyExact(a, home), Math.multiplyExact(b, rest)), 500L) / 1_000L
        }
    }

    // endregion

    // region How busy each hour is for every trip

    val DAY_SHAPE: List<Long> = listOf(
        100, 100, 100, 100, 100, 100, 720, 1500, 1800, 1500, 800, 820,
        840, 860, 880, 900, 1500, 1500, 1800, 1500, 1000, 1020, 1040, 100,
    )

    /** A weekend day's, for a world with weekly demand. */
    val WEEKEND_SHAPE: List<Long> = listOf(
        67, 75, 83, 80, 75, 38, 216, 417, 741, 1350, 1257, 1523,
        1365, 1474, 1509, 1238, 1375, 1059, 1440, 1500, 1000, 1020, 1300, 150,
    )

    /** A working day's with tidal demand. */
    val TIDAL_DAY_SHAPE: List<Long> = listOf(
        200, 10, 10, 10, 10, 10, 450, 1500, 1800, 1500, 1200, 1200,
        1200, 1200, 1200, 1200, 1500, 1500, 1800, 1500, 1000, 1020, 1040, 450,
    )

    /** A weekend day's or a holiday's with tidal demand. */
    val TIDAL_WEEKEND_SHAPE: List<Long> = listOf(
        160, 10, 10, 10, 10, 10, 260, 410, 585, 850, 1320, 1775,
        1840, 2005, 2035, 1995, 1935, 1720, 1305, 1195, 1355, 1465, 1190, 550,
    )

    // endregion

    // region The week

    /** Each weekday's trips, in thousandths of a day's, Sunday first. */
    val WEEKDAY_FACTORS: List<Long> = listOf(840, 1_040, 1_020, 1_020, 1_040, 1_120, 920)

    /** The weekday of game day [day], 0 for Sunday to 6 for Saturday: a game starts on a Monday. */
    fun weekday(day: Long): Int = Math.floorMod(Math.addExact(day, 1L), 7L).toInt()

    /** Whether game day [day] is a Saturday or a Sunday. */
    fun isWeekend(day: Long): Boolean = weekday(day).let { it == 0 || it == 6 }

    /** [trips] a day times day [day]'s [WEEKDAY_FACTORS], rounded half up. */
    fun trips(trips: Long, day: Long): Long =
        Math.addExact(Math.multiplyExact(trips, WEEKDAY_FACTORS[weekday(day)]), 500L) / 1_000L

    // endregion
}
