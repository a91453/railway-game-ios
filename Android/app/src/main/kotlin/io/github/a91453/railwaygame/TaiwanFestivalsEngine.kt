package io.github.a91453.railwaygame

/*
 * Decision 2149 (iOS decisions 576 and 1107): Taiwan's named festivals (Dajia
 * Mazu pilgrimage, Lantern Festival / Pingxi sky lanterns, New Year's Eve at
 * Taipei 101, and Mid-Autumn moon-viewing), a 1:1 port of GameCore's
 * `Passenger/TaiwanFestivals.swift`.
 *
 * Reuses [FestivalKind], [FestivalSite], [CatalogPlanPoint],
 * [CatalogWorldBounds], [GameHolidayCalendar], [MultiRegionJson] and
 * [TaiwanHolidaysEngine] already in this package. Pure values and whole
 * numbers only: what Swift does to `GameWorld` in place (`setFestivalSites`),
 * this answers as a new list of sites; stations and lines are passed in as
 * immutable snapshots. GameCore stays the one authority for a world's
 * festivals; nothing in the app reads this engine yet. Where Swift traps on
 * overflow, this throws [ArithmeticException]. Change iOS first: the unit
 * tests lock the Swift source directly.
 */

/** What brings a station's demand event crowd (iOS `DemandEventKind`). */
internal enum class TaiwanFestivalDemandEventKind(override val rawValue: String) : MultiRegionRawValue {
    /** A large exhibition near the station (大型展覽). */
    EXHIBITION("exhibition"),

    /** A crowd surge, such as a concert or a match (大量人潮事件). */
    CROWD_SURGE("crowdSurge"),

    /** A festival held on a calendar or lunar date every year: never randomly drawn. */
    FESTIVAL("festival"),
    ;

    companion object {
        fun of(rawValue: String): TaiwanFestivalDemandEventKind? = entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(json: JsonValue): TaiwanFestivalDemandEventKind = MultiRegionJson.asEnum(json)
    }
}

/**
 * One station's demand raised for some whole days (iOS `DemandEvent`), as
 * produced by named festivals and held at event venues.
 */
internal data class TaiwanFestivalDemandEvent(
    val kind: TaiwanFestivalDemandEventKind,
    /** Station ID raw value (`StationID.rawValue`). */
    val station: Long,
    /** The game day it was announced. */
    val announced: Long,
    /** The first game day it runs, and the day after its last. */
    val start: Long,
    val end: Long,
    /** How much it adds to the station's demand, in thousandths. */
    val boost: Long,
    /** The named festival it is (decision 576), or `null` for others. */
    val festival: FestivalKind? = null,
    /** Decision 730: opening and closing minute of the day on the half hour, or both `null` for all day. */
    val opens: Long? = null,
    val closes: Long? = null,
    /** Decision 768: catalogue key of the venue it is held at, or `null` for others. */
    val venue: String? = null,
) : MultiRegionEncodable {
    /** Whether it runs on game day [onDay]. */
    fun isActive(onDay: Long): Boolean = start <= onDay && onDay < end

    /** Whether all invariants of iOS `DemandEvent.isValid` hold. */
    val isValid: Boolean
        get() {
            if (announced > start || start >= end || boost !in 1L..MAXIMUM_BOOST) return false
            if (venue != null && (venue.isEmpty() || venue.encodeToByteArray().size > MAXIMUM_VENUE_ID_UTF8_BYTES)) {
                return false
            }
            val hoursOk = when {
                opens == null && closes == null -> true
                opens != null && closes != null ->
                    opens in EARLIEST_OPENING until closes &&
                        closes <= LATEST_CLOSING &&
                        opens % 30L == 0L &&
                        closes % 30L == 0L
                else -> false
            }
            if (!hoursOk) return false
            val days = try {
                Math.subtractExact(end, start)
            } catch (_: ArithmeticException) {
                return false
            }
            return days <= MAXIMUM_DURATION_DAYS
        }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "announced" to MultiRegionJson.number(announced),
        "boost" to MultiRegionJson.number(boost),
        "closes" to closes?.let(MultiRegionJson::number),
        "end" to MultiRegionJson.number(end),
        "festival" to festival?.let(TaiwanFestivalsEngine::festivalKindToJson),
        "kind" to kind.toJson(),
        "opens" to opens?.let(MultiRegionJson::number),
        "start" to MultiRegionJson.number(start),
        "station" to MultiRegionJson.number(station),
        "venue" to venue?.let(MultiRegionJson::text),
    )

    companion object {
        const val EARLIEST_OPENING: Long = 120L
        const val LATEST_CLOSING: Long = 1_350L
        const val MAXIMUM_BOOST: Long = 2_000L
        const val MAXIMUM_DURATION_DAYS: Long = 30L
        const val MAXIMUM_VENUE_ID_UTF8_BYTES: Int = 64

        fun fromJson(json: JsonValue): TaiwanFestivalDemandEvent {
            val members = MultiRegionJsonObject(json)
            return TaiwanFestivalDemandEvent(
                kind = members.enum("kind"),
                station = members.long("station"),
                announced = members.long("announced"),
                start = members.long("start"),
                end = members.long("end"),
                boost = members.long("boost"),
                festival = members.optional("festival")?.let(TaiwanFestivalsEngine::festivalKindFromJson),
                opens = members.optional("opens")?.let(MultiRegionJson::asLong),
                closes = members.optional("closes")?.let(MultiRegionJson::asLong),
                venue = members.optional("venue")?.let(MultiRegionJson::asText),
            )
        }
    }
}

/** A station snapshot for festival and event-venue reach queries. */
internal data class TaiwanFestivalStation(
    val id: Long,
    val point: CatalogPlanPoint,
    /** Whether `GameWorld.allowsService(at:)` is true for this station. */
    val allowsService: Boolean = true,
    /** Whether `GameWorld.stationDemand(of:) != nil` for this station. */
    val hasDemand: Boolean = true,
)

/** One service pattern of a line: its assigned trains flag and stop indices into the line's stops. */
internal data class TaiwanFestivalLinePattern(
    val hasTrains: Boolean,
    val calls: List<Int>,
)

/** A service line snapshot matching `ServiceLine.isFreight` and `ServiceLine.hasTrainsCalling(at:)`. */
internal data class TaiwanFestivalLine(
    val isFreight: Boolean = false,
    val stops: List<Long>,
    val hasMainTrains: Boolean = true,
    val patterns: List<TaiwanFestivalLinePattern> = emptyList(),
) {
    /** Whether a train of the line calls at [stationId] (iOS `ServiceLine.hasTrainsCalling(at:)`). */
    fun hasTrainsCalling(stationId: Long): Boolean {
        if (hasMainTrains && stationId in stops) return true
        return patterns.any { pattern ->
            pattern.hasTrains && pattern.calls.any { index -> index in stops.indices && stops[index] == stationId }
        }
    }
}

/** World snapshot read by [TaiwanFestivalsEngine] and [EventVenuesEngine]. */
internal data class TaiwanFestivalWorld(
    val bounds: CatalogWorldBounds,
    val stations: List<TaiwanFestivalStation>,
    val lines: List<TaiwanFestivalLine>,
)

/**
 * Pure 1:1 port of GameCore's `Passenger/TaiwanFestivals.swift`: festival
 * constants, lunar date table (2025..2100 with 19-year wrap), site placement,
 * station reach lookup, and midnight festival announcements.
 */
internal object TaiwanFestivalsEngine {
    /** `Tourism.reach` (`Land.catchmentRadius`): 800 m in world units (64 units/m). */
    const val TOURISM_REACH: Long = 51_200L

    /** How near a station must be to a festival site (or venue): twice a sight's reach (1,600 m). */
    const val REACH: Long = TOURISM_REACH * 2L

    /** The most stations one place's festival raises: the nearest. */
    const val STATIONS_PER_SITE: Int = 3

    /** `WorldCoordinate.limit` (2^29): maximum magnitude of a decoded `PlanPoint` component. */
    const val WORLD_COORDINATE_LIMIT: Long = 1L shl 29

    /**
     * For each real year from 2025 to 2100 (76 rows), the Gregorian month and
     * day (MMDD) of the Lantern Festival (1/15 lunar) and of the first day of
     * the third lunar month (Dajia Mazu pilgrimage start).
     */
    val lunarDates: List<List<Int>> = listOf(
        listOf(212, 329), // 2025
        listOf(303, 417), // 2026
        listOf(220, 407), // 2027
        listOf(209, 326), // 2028
        listOf(227, 414), // 2029
        listOf(217, 403), // 2030
        listOf(206, 323), // 2031
        listOf(225, 410), // 2032
        listOf(214, 331), // 2033
        listOf(305, 419), // 2034
        listOf(222, 408), // 2035
        listOf(211, 328), // 2036
        listOf(301, 416), // 2037
        listOf(218, 405), // 2038
        listOf(207, 325), // 2039
        listOf(226, 411), // 2040
        listOf(215, 401), // 2041
        listOf(205, 420), // 2042
        listOf(224, 410), // 2043
        listOf(213, 329), // 2044
        listOf(303, 417), // 2045
        listOf(220, 406), // 2046
        listOf(209, 326), // 2047
        listOf(228, 413), // 2048
        listOf(216, 402), // 2049
        listOf(206, 323), // 2050
        listOf(225, 411), // 2051
        listOf(215, 331), // 2052
        listOf(305, 419), // 2053
        listOf(222, 408), // 2054
        listOf(211, 328), // 2055
        listOf(229, 415), // 2056
        listOf(218, 404), // 2057
        listOf(207, 324), // 2058
        listOf(226, 412), // 2059
        listOf(216, 401), // 2060
        listOf(204, 322), // 2061
        listOf(223, 410), // 2062
        listOf(212, 330), // 2063
        listOf(302, 417), // 2064
        listOf(219, 406), // 2065
        listOf(209, 326), // 2066
        listOf(228, 414), // 2067
        listOf(217, 402), // 2068
        listOf(206, 323), // 2069
        listOf(225, 411), // 2070
        listOf(214, 331), // 2071
        listOf(304, 418), // 2072
        listOf(221, 407), // 2073
        listOf(210, 327), // 2074
        listOf(301, 415), // 2075
        listOf(219, 404), // 2076
        listOf(207, 324), // 2077
        listOf(226, 412), // 2078
        listOf(216, 402), // 2079
        listOf(205, 321), // 2080
        listOf(223, 409), // 2081
        listOf(212, 329), // 2082
        listOf(303, 417), // 2083
        listOf(220, 405), // 2084
        listOf(209, 326), // 2085
        listOf(228, 414), // 2086
        listOf(217, 403), // 2087
        listOf(207, 323), // 2088
        listOf(224, 411), // 2089
        listOf(213, 331), // 2090
        listOf(304, 419), // 2091
        listOf(221, 407), // 2092
        listOf(210, 327), // 2093
        listOf(301, 415), // 2094
        listOf(219, 405), // 2095
        listOf(208, 324), // 2096
        listOf(226, 412), // 2097
        listOf(215, 402), // 2098
        listOf(204, 420), // 2099
        listOf(223, 410), // 2100
    )

    /** How many days [kind] runs (iOS `FestivalKind.days`). */
    fun days(kind: FestivalKind): Long = when (kind) {
        FestivalKind.MAZU_PROCESSION -> 9L
        FestivalKind.LANTERN_FESTIVAL -> 3L
        FestivalKind.NEW_YEARS_EVE, FestivalKind.MID_AUTUMN -> 1L
    }

    /** How much [kind] adds to a station's demand, in thousandths (iOS `FestivalKind.boost`). */
    fun boost(kind: FestivalKind): Long = when (kind) {
        FestivalKind.MAZU_PROCESSION -> 800L
        FestivalKind.LANTERN_FESTIVAL -> 1_000L
        FestivalKind.NEW_YEARS_EVE -> 1_200L
        FestivalKind.MID_AUTUMN -> 400L
    }

    /** How many days before [kind] starts it is announced (iOS `FestivalKind.notice`). */
    fun notice(kind: FestivalKind): Long = when (kind) {
        FestivalKind.MAZU_PROCESSION -> 14L
        FestivalKind.LANTERN_FESTIVAL -> 7L
        FestivalKind.NEW_YEARS_EVE -> 5L
        FestivalKind.MID_AUTUMN -> 3L
    }

    /** The half-open hours of the day [kind] draws its crowd (iOS `FestivalKind.hours`). */
    fun hours(kind: FestivalKind): OpenEndRange<Int> = when (kind) {
        FestivalKind.MAZU_PROCESSION -> 0..<24
        FestivalKind.LANTERN_FESTIVAL -> 17..<23
        FestivalKind.NEW_YEARS_EVE -> 20..<24
        FestivalKind.MID_AUTUMN -> 17..<23
    }

    /**
     * The lunar dates `[lanternFestival, mazuProcession]` (MMDD) of real year
     * [ofRealYear], wrapping outside 2025..2100 by the 19-year cycle.
     */
    fun lunarDates(ofRealYear: Long): List<Int> {
        val first = TaiwanHolidaysEngine.FIRST_TABLE_YEAR
        val last = first + lunarDates.size.toLong() - 1L
        val cycle = TaiwanHolidaysEngine.CYCLE
        var inside = ofRealYear
        if (inside > last) {
            val steps = Math.addExact(Math.subtractExact(inside, last), cycle - 1L) / cycle
            inside = Math.subtractExact(inside, Math.multiplyExact(steps, cycle))
        } else if (inside < first) {
            val steps = Math.addExact(Math.subtractExact(first, inside), cycle - 1L) / cycle
            inside = Math.addExact(inside, Math.multiplyExact(steps, cycle))
        }
        return lunarDates[(inside - first).toInt()]
    }

    /** The first game day of [kind] in game year [inGameYear] (game year 0 is 2026). */
    fun start(kind: FestivalKind, inGameYear: Long): Long {
        val real = Math.addExact(TaiwanHolidaysEngine.FIRST_GAME_YEAR, inGameYear)
        val mmdd = when (kind) {
            FestivalKind.MAZU_PROCESSION -> lunarDates(ofRealYear = real)[1]
            FestivalKind.LANTERN_FESTIVAL -> lunarDates(ofRealYear = real)[0]
            FestivalKind.NEW_YEARS_EVE -> 1_231
            FestivalKind.MID_AUTUMN -> TaiwanHolidaysEngine.lunarDates(ofRealYear = real)[3]
        }
        return TaiwanHolidaysEngine.day(mmdd, inYear = inGameYear)
    }

    /** Whether [kind] starts on game day [onDay] (iOS `FestivalKind.starts(onDay:)`). */
    fun starts(kind: FestivalKind, onDay: Long): Boolean =
        start(kind, inGameYear = GameHolidayCalendar.yearOfDay(onDay)) == onDay

    // region JSON codecs (iOS `Codable`)

    fun festivalKindFromRaw(rawValue: String): FestivalKind? =
        FestivalKind.entries.firstOrNull { it.rawValue == rawValue }

    fun festivalKindToJson(kind: FestivalKind): JsonValue = MultiRegionJson.text(kind.rawValue)

    fun festivalKindFromJson(json: JsonValue): FestivalKind {
        val raw = MultiRegionJson.asText(json)
        return festivalKindFromRaw(raw) ?: throw MultiRegionDecodingException("\"$raw\" is not a FestivalKind.")
    }

    fun isPlanPointWithinLimits(point: CatalogPlanPoint): Boolean =
        point.x in -WORLD_COORDINATE_LIMIT..WORLD_COORDINATE_LIMIT &&
            point.y in -WORLD_COORDINATE_LIMIT..WORLD_COORDINATE_LIMIT

    fun planPointToJson(point: CatalogPlanPoint): JsonValue = MultiRegionJson.obj(
        "x" to MultiRegionJson.number(point.x),
        "y" to MultiRegionJson.number(point.y),
    )

    /** Decodes `{"x", "y"}`, rejecting a component beyond `±2^29` (iOS `PlanPoint.init(from:)`). */
    fun planPointFromJson(json: JsonValue): CatalogPlanPoint {
        val members = MultiRegionJsonObject(json)
        val point = CatalogPlanPoint(x = members.long("x"), y = members.long("y"))
        if (!isPlanPointWithinLimits(point)) {
            throw MultiRegionDecodingException("A plan point lies beyond $WORLD_COORDINATE_LIMIT.")
        }
        return point
    }

    fun festivalSiteToJson(site: FestivalSite): JsonValue = MultiRegionJson.obj(
        "kind" to festivalKindToJson(site.kind),
        "point" to planPointToJson(site.point),
    )

    fun festivalSiteFromJson(json: JsonValue): FestivalSite {
        val members = MultiRegionJsonObject(json)
        return FestivalSite(
            kind = festivalKindFromJson(members.value("kind")),
            point = planPointFromJson(members.value("point")),
        )
    }

    // endregion

    // region GameWorld rules

    /**
     * Sets the places festivals are held at, one per [FestivalKind] (the last
     * in-bounds site of a kind wins), ordered by [FestivalKind.entries]
     * (iOS `GameWorld.setFestivalSites(_:)`). Returns `null` when demand
     * events are off.
     */
    fun setFestivalSites(
        demandEventsEnabled: Boolean,
        bounds: CatalogWorldBounds,
        sites: List<FestivalSite>,
    ): List<FestivalSite>? {
        if (!demandEventsEnabled) return null
        val kept = HashMap<FestivalKind, FestivalSite>()
        for (site in sites) {
            if (site.point.x in 0L until bounds.width && site.point.y in 0L until bounds.height) {
                kept[site.kind] = site
            }
        }
        return FestivalKind.entries.mapNotNull { kept[it] }
    }

    /** Whether [sites] satisfy the invariants of `GameWorld.demandEventProblem()`. */
    fun areSitesValid(sites: List<FestivalSite>, bounds: CatalogWorldBounds): Boolean =
        sites.size <= FestivalKind.entries.size &&
            sites.map { it.kind }.toSet().size == sites.size &&
            sites.all { it.point.x in 0L until bounds.width && it.point.y in 0L until bounds.height }

    /**
     * The nearest stations to [near], at most [STATIONS_PER_SITE] within
     * [REACH], that allow service, have demand, and are called at by a
     * passenger line with trains, broken on equal distance by lower station ID
     * (iOS `GameWorld.festivalStations(near:)`).
     */
    fun festivalStations(near: CatalogPlanPoint, world: TaiwanFestivalWorld): List<Long> {
        val limit = REACH * REACH
        val found = ArrayList<Pair<Long, Long>>()
        for (station in world.stations) {
            val dx = Math.subtractExact(station.point.x, near.x)
            val dy = Math.subtractExact(station.point.y, near.y)
            val squared = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
            if (squared > limit || !station.allowsService || !station.hasDemand) continue
            if (world.lines.none { !it.isFreight && it.hasTrainsCalling(station.id) }) continue
            found.add(station.id to squared)
        }
        found.sortWith(compareBy({ it.second }, { it.first }))
        return found.take(STATIONS_PER_SITE).map { it.first }
    }

    /**
     * The named festivals announced at the midnight that began game day
     * [onDay]: each place's, when its festival starts after its notice
     * (iOS `GameWorld.namedFestivalEvents(on:sites:)`).
     */
    fun namedFestivalEvents(
        onDay: Long,
        sites: List<FestivalSite>,
        world: TaiwanFestivalWorld,
    ): List<TaiwanFestivalDemandEvent> {
        val events = ArrayList<TaiwanFestivalDemandEvent>()
        for (site in sites) {
            val start = Math.addExact(onDay, notice(site.kind))
            if (!starts(site.kind, onDay = start)) continue
            val end = Math.addExact(start, days(site.kind))
            val eventBoost = boost(site.kind)
            for (station in festivalStations(near = site.point, world = world)) {
                events.add(
                    TaiwanFestivalDemandEvent(
                        kind = TaiwanFestivalDemandEventKind.FESTIVAL,
                        station = station,
                        announced = onDay,
                        start = start,
                        end = end,
                        boost = eventBoost,
                        festival = site.kind,
                    ),
                )
            }
        }
        return events
    }

    // endregion
}
