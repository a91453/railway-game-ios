package io.github.a91453.railwaygame

/*
 * Decision 2135: a 1:1 pure-value Kotlin port of GameCore's
 * `Passenger/DemandEvents.swift` (together with the venue, festival and wave
 * helpers it invokes from `EventVenues.swift`, `TaiwanFestivals.swift` and
 * `PassengerDemand.swift`).
 *
 * Exhibitions and crowd surges are drawn deterministically from a world's
 * 32-bit seed via FNV-1a (`SeedDraw`), announced ahead of time, and raise a
 * station's daily demand by `1 + boost` (in thousandths) while active. Crowd
 * surges carry evening opening and closing times on the half hour (decision
 * 730), and real venues draw matching events by seat capacity when a passenger
 * line reaches them (decision 768).
 *
 * Pure values and exact integer arithmetic only (`Long`, `Int`, `UInt`):
 * GameCore stays the single authority for game state, and nothing in the app
 * reads this engine yet. Where Swift traps on integer overflow this throws an
 * [ArithmeticException]. Change iOS first: the JVM tests read the Swift source
 * directly.
 */

/** What brings a station's temporary demand boost (GameCore `DemandEventKind`). */
internal enum class DemandEventKind(override val rawValue: String) : MultiRegionRawValue {
    /** A large exhibition near the station. */
    EXHIBITION("exhibition"),

    /** A crowd surge, such as a concert or a match. */
    CROWD_SURGE("crowdSurge"),

    /** A recurring festival held on its scheduled date every year; never randomly drawn. */
    FESTIVAL("festival"),
    ;

    companion object {
        fun fromRaw(rawValue: String): DemandEventKind? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** One station's demand raised for some whole days (GameCore `DemandEvent`). */
internal data class DemandEvent(
    val kind: DemandEventKind,
    /** Raw value of `StationID`. */
    val station: Long,
    /** The game day it was announced. */
    val announced: Long,
    /** The first game day it runs (inclusive). */
    val start: Long,
    /** The game day after its last active day (exclusive). */
    val end: Long,
    /** How much it adds to the station's demand, in thousandths. */
    val boost: Long,
    /** The named festival it represents, or `null` for non-named events. */
    val festival: FestivalKind? = null,
    /**
     * Decision 730: the minute of the day it opens and closes, each day it
     * runs, on the half hour; both `null` for an all-day event.
     */
    val opens: Long? = null,
    val closes: Long? = null,
    /**
     * Decision 768: the catalogue key of the real venue it is held at, or
     * `null` for traffic-drawn and festival events.
     */
    val venue: String? = null,
) : MultiRegionEncodable {
    /** Whether this event runs on game day [day]. */
    fun isActive(day: Long): Boolean = start <= day && day < end

    /** Whether every field satisfies GameCore's save-validation invariants without overflow. */
    val isValid: Boolean
        get() {
            if (announced > start || start >= end || boost !in MINIMUM_BOOST..MAXIMUM_BOOST) return false
            if (venue != null && (venue.isEmpty() || venue.encodeToByteArray().size > MAXIMUM_VENUE_UTF8_BYTES)) {
                return false
            }
            when {
                opens == null && closes == null -> Unit
                opens != null && closes != null -> {
                    if (
                        opens < EARLIEST_OPENING ||
                        opens >= closes ||
                        closes > LATEST_CLOSING ||
                        opens % DemandEventsEngine.HALF_HOUR_MINUTES != 0L ||
                        closes % DemandEventsEngine.HALF_HOUR_MINUTES != 0L
                    ) {
                        return false
                    }
                }
                else -> return false
            }
            val days = try {
                Math.subtractExact(end, start)
            } catch (_: ArithmeticException) {
                return false
            }
            return days <= MAXIMUM_DAYS
        }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "announced" to MultiRegionJson.number(announced),
        "boost" to MultiRegionJson.number(boost),
        "closes" to closes?.let(MultiRegionJson::number),
        "end" to MultiRegionJson.number(end),
        "festival" to festival?.let { MultiRegionJson.text(it.rawValue) },
        "kind" to kind.toJson(),
        "opens" to opens?.let(MultiRegionJson::number),
        "start" to MultiRegionJson.number(start),
        "station" to MultiRegionJson.number(station),
        "venue" to venue?.let(MultiRegionJson::text),
    )

    companion object {
        /** Earliest opening minute (02:00) so the pre-event wave stays inside the day. */
        const val EARLIEST_OPENING: Long = 120L

        /** Latest closing minute (22:30) so the post-event wave stays inside the day. */
        const val LATEST_CLOSING: Long = 1_350L

        const val MINIMUM_BOOST: Long = 1L
        const val MAXIMUM_BOOST: Long = 2_000L
        const val MAXIMUM_DAYS: Long = 30L
        const val MAXIMUM_VENUE_UTF8_BYTES: Int = 64

        fun fromJson(json: JsonValue): DemandEvent {
            val members = MultiRegionJsonObject(json)
            return DemandEvent(
                kind = members.enum("kind"),
                station = members.long("station"),
                announced = members.long("announced"),
                start = members.long("start"),
                end = members.long("end"),
                boost = members.long("boost"),
                festival = members.optional("festival")?.let(DemandEventsEngine::festivalKindFromJson),
                opens = members.optional("opens")?.let(MultiRegionJson::asLong),
                closes = members.optional("closes")?.let(MultiRegionJson::asLong),
                venue = members.optional("venue")?.let(MultiRegionJson::asText),
            )
        }
    }
}

/**
 * The demand-event schedule of a world (GameCore `DemandEventSchedule`): its
 * deterministic seed, announced and active events, next draw day, draw counter,
 * named festival sites and real event venues.
 */
internal data class DemandEventSchedule(
    val seed: UInt,
    /** Announced and not-yet-over events, in the order they were appended. */
    val events: List<DemandEvent> = emptyList(),
    /** The game day on which the next event is drawn. */
    val nextDraw: Long,
    /** How many draws have occurred; each draw's FNV-1a keys include this counter. */
    val draws: Long = 0L,
    /** Places where named festivals are held (decision 576). */
    val sites: List<FestivalSite> = emptyList(),
    /** Real venues that host matching events when reached by a passenger line (decision 768). */
    val venues: List<EventVenue> = emptyList(),
) : MultiRegionEncodable {
    /** 32-bit FNV-1a hash over UTF-8 `"$seed|$key"`. */
    fun hash(key: String): UInt = SeedDraw(seed).hash(key)

    /** A deterministic whole number in [range] derived from [hash] of [key]. */
    fun roll(key: String, range: LongRange): Long = SeedDraw(seed).roll(key, range)

    /** Encodes with sorted keys; `"sites"` and `"venues"` are omitted when empty, matching Swift. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "draws" to MultiRegionJson.number(draws),
        "events" to MultiRegionJson.array(events),
        "nextDraw" to MultiRegionJson.number(nextDraw),
        "seed" to MultiRegionJson.number(seed.toLong()),
        "sites" to if (sites.isNotEmpty()) JsonValue.Array(sites.map(DemandEventsEngine::festivalSiteToJson)) else null,
        "venues" to if (venues.isNotEmpty()) JsonValue.Array(venues.map(DemandEventsEngine::eventVenueToJson)) else null,
    )

    companion object {
        /** Upper bound on counted draws so incrementing never overflows. */
        const val MAXIMUM_DRAWS: Long = 1L shl 40

        /** Maximum number of events held at once in a save. */
        const val MAXIMUM_EVENTS: Int = 64

        /** Maximum number of named festival sites: one per [FestivalKind]. */
        val MAXIMUM_SITES: Int = FestivalKind.entries.size

        const val FIRST_DRAW_MIN_DAYS: Long = 3L
        const val FIRST_DRAW_MAX_DAYS: Long = 7L

        /** Starts a fresh schedule on game day [fromDay]; the first draw falls 3 to 7 days later. */
        fun create(seed: UInt, fromDay: Long): DemandEventSchedule {
            val offset = SeedDraw(seed).roll("first", FIRST_DRAW_MIN_DAYS..FIRST_DRAW_MAX_DAYS)
            return DemandEventSchedule(
                seed = seed,
                events = emptyList(),
                nextDraw = Math.addExact(fromDay, offset),
                draws = 0L,
            )
        }

        fun fromJson(json: JsonValue): DemandEventSchedule {
            val members = MultiRegionJsonObject(json)
            val rawSeed = members.long("seed")
            if (rawSeed !in 0L..UInt.MAX_VALUE.toLong()) {
                throw MultiRegionDecodingException("\"seed\" is outside UInt32 range: $rawSeed.")
            }
            val sites = members.optional("sites")
                ?.let { MultiRegionJson.list(it, DemandEventsEngine::festivalSiteFromJson) }
                ?: emptyList()
            val venues = members.optional("venues")
                ?.let { MultiRegionJson.list(it, DemandEventsEngine::eventVenueFromJson) }
                ?: emptyList()
            return DemandEventSchedule(
                seed = rawSeed.toUInt(),
                events = members.list("events", DemandEvent::fromJson),
                nextDraw = members.long("nextDraw"),
                draws = members.long("draws"),
                sites = sites,
                venues = venues,
            )
        }
    }
}

/** One station's daily passenger trips, in world passenger-record order. */
internal data class DemandEventStationFlow(
    val station: Long,
    val dailyTrips: Long,
)

/** One station's location and passenger-service eligibility for venue/festival matching. */
internal data class DemandEventStationSite(
    val station: Long,
    val point: CatalogPlanPoint,
    /** Matches `allowsService(at:) && stationDemand(of:) != nil`. */
    val acceptsPassengers: Boolean = true,
    /** Matches `lines.contains { !$0.isFreight && $0.hasTrainsCalling(at:) }`. */
    val hasPassengerLineCalling: Boolean = true,
)

/** One recurring scenario festival definition (GameCore `ScenarioEvent`). */
internal data class DemandEventScenarioFestival(
    val station: Long,
    val dayOfYear: Long,
    val days: Long,
    val boost: Long,
    val notice: Long,
    val follows: FestivalKind? = null,
)

/** Scenario festival context read at midnight (GameCore `ScenarioState`). */
internal data class DemandEventScenarioContext(
    val startDay: Long,
    val events: List<DemandEventScenarioFestival>,
)

/** Result of drawing a real event venue and its nearest eligible station. */
internal data class DemandEventVenueHit(
    val venue: EventVenue,
    val station: Long,
)

/** Pure-value rules of GameCore's `DemandEvents.swift` and its venue/festival helpers. */
internal object DemandEventsEngine {
    const val BASE_DEMAND_MULTIPLIER: Long = 1_000L
    const val BUSIEST_FIFTH_WEIGHT: Long = 10L
    const val NORMAL_STATION_WEIGHT: Long = 1L

    const val GAP_MIN_DAYS: Long = 8L
    const val GAP_MAX_DAYS: Long = 12L
    const val STATIONS_PER_CADENCE_STEP: Long = 10L

    const val WAIT_MIN_DAYS: Long = 2L
    const val WAIT_MAX_DAYS: Long = 5L
    const val EXHIBITION_MIN_DAYS: Long = 3L
    const val EXHIBITION_MAX_DAYS: Long = 7L
    const val CROWD_SURGE_MIN_DAYS: Long = 1L
    const val CROWD_SURGE_MAX_DAYS: Long = 2L
    const val EXHIBITION_MIN_BOOST: Long = 200L
    const val EXHIBITION_MAX_BOOST: Long = 500L
    const val CROWD_SURGE_MIN_BOOST: Long = 500L
    const val CROWD_SURGE_MAX_BOOST: Long = 1_000L

    /** Crowd surge opening window: 17:00 (1,020 min) through 19:00 (1,140 min) on the half hour. */
    const val CROWD_SURGE_FIRST_OPEN_MINUTE: Long = 1_020L
    const val CROWD_SURGE_OPEN_STEPS: Long = 4L

    /** Crowd surge duration window: 2 h (120 min) through 3.5 h (210 min) on the half hour. */
    const val CROWD_SURGE_MIN_DURATION_MINUTES: Long = 120L
    const val CROWD_SURGE_DURATION_STEPS: Long = 3L
    const val HALF_HOUR_MINUTES: Long = 30L

    /** Real venue bounds (GameCore `EventVenue`). */
    const val MAXIMUM_VENUES: Int = 64
    const val MAXIMUM_VENUE_SEATS: Long = 200_000L

    /** Station catchment radius (`Land.catchmentRadius`, 800 m) and venue/festival reach (1.6 km). */
    const val LAND_CATCHMENT_RADIUS: Long = 51_200L
    const val VENUE_AND_FESTIVAL_REACH: Long = LAND_CATCHMENT_RADIUS * 2L
    const val STATIONS_PER_FESTIVAL_SITE: Int = 3

    // region Calendar & boost helpers

    /** Game day index of [time] (GameCore `GameWorld.dayIndex(of:)`). */
    fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    /** Zero-based day within the game year (GameCore `GameCalendar.dayOfYear(_:)`). */
    fun dayOfYear(day: Long): Long = day - GameHolidayCalendar.day(GameHolidayCalendar.yearOfDay(day), 1, 1)

    /** Demand boost (in thousandths) added by a named Taiwan festival (`FestivalKind.boost`). */
    fun festivalBoost(kind: FestivalKind): Long = when (kind) {
        FestivalKind.MAZU_PROCESSION -> 800L
        FestivalKind.LANTERN_FESTIVAL -> 1_000L
        FestivalKind.NEW_YEARS_EVE -> 1_200L
        FestivalKind.MID_AUTUMN -> 400L
    }

    /** Whether a venue of [venueKind] hosts demand events of [eventKind] (`EventVenueKind.holds(_:)`). */
    fun venueHolds(venueKind: EventVenueKind, eventKind: DemandEventKind): Boolean = when (venueKind) {
        EventVenueKind.STADIUM, EventVenueKind.ARENA -> eventKind == DemandEventKind.CROWD_SURGE
        EventVenueKind.EXHIBITION_HALL -> eventKind == DemandEventKind.EXHIBITION
    }

    /** Whether [venue] satisfies GameCore's `EventVenue.isValid`. */
    fun isVenueValid(venue: EventVenue): Boolean =
        venue.id.isNotEmpty() &&
            venue.id.encodeToByteArray().size <= DemandEvent.MAXIMUM_VENUE_UTF8_BYTES &&
            venue.seats in 1L..MAXIMUM_VENUE_SEATS

    // endregion

    // region Commands

    /**
     * Turns demand events on with [seed] on game day [day], or off with `null`.
     * Passing the same seed is a no-op; switching to a new seed starts a fresh
     * schedule while preserving existing [DemandEventSchedule.sites] and
     * [DemandEventSchedule.venues].
     */
    fun setDemandEvents(current: DemandEventSchedule?, seed: UInt?, day: Long): DemandEventSchedule? {
        if (seed == null) return null
        if (current != null && current.seed == seed) return current
        val sites = current?.sites.orEmpty()
        val venues = current?.venues.orEmpty()
        return DemandEventSchedule.create(seed = seed, fromDay = day).copy(sites = sites, venues = venues)
    }

    fun setDemandEvents(current: DemandEventSchedule?, seed: UInt?, now: GameTime): DemandEventSchedule? =
        setDemandEvents(current = current, seed = seed, day = dayIndex(now))

    /**
     * Sets the real venues held by [schedule] (`GameWorld.setEventVenues(_:)`).
     * Invalid venues, venues outside [bounds], duplicates after the first of an
     * id, and entries past [MAXIMUM_VENUES] are dropped. Returns `null` when
     * demand events are off.
     */
    fun setEventVenues(
        schedule: DemandEventSchedule?,
        venues: List<EventVenue>,
        bounds: CatalogWorldBounds,
    ): DemandEventSchedule? {
        if (schedule == null) return null
        val kept = ArrayList<EventVenue>()
        val keys = HashSet<String>()
        for (venue in venues) {
            if (!isVenueValid(venue) || !containsPoint(bounds, venue.point)) continue
            if (kept.size >= MAXIMUM_VENUES || !keys.add(venue.id)) continue
            kept.add(venue)
        }
        return schedule.copy(venues = kept)
    }

    /**
     * Sets the named festival sites held by [schedule] (`GameWorld.setFestivalSites(_:)`).
     * Sites outside [bounds] are dropped, the last site of each [FestivalKind]
     * wins, and the kept sites follow [FestivalKind.entries] order. Returns
     * `null` when demand events are off.
     */
    fun setFestivalSites(
        schedule: DemandEventSchedule?,
        sites: List<FestivalSite>,
        bounds: CatalogWorldBounds,
    ): DemandEventSchedule? {
        if (schedule == null) return null
        val kept = LinkedHashMap<FestivalKind, FestivalSite>()
        for (site in sites) {
            if (containsPoint(bounds, site.point)) {
                kept[site.kind] = site
            }
        }
        return schedule.copy(sites = FestivalKind.entries.mapNotNull { kept[it] })
    }

    // endregion

    // region Queries

    /** Events active at [station] on game day [day]. */
    fun activeDemandEvents(schedule: DemandEventSchedule?, station: Long, day: Long): List<DemandEvent> =
        schedule?.events?.filter { it.station == station && it.isActive(day) }.orEmpty()

    fun activeDemandEvents(schedule: DemandEventSchedule?, station: Long, now: GameTime): List<DemandEvent> =
        activeDemandEvents(schedule = schedule, station = station, day = dayIndex(now))

    /**
     * Demand multiplier at [station] on game day [day], in thousandths: 1,000
     * plus the largest active boost there (`1 + max(boost)`).
     */
    fun demandMultiplier(schedule: DemandEventSchedule?, station: Long, day: Long): Long {
        if (schedule == null) return BASE_DEMAND_MULTIPLIER
        var maxBoost = 0L
        for (event in schedule.events) {
            if (event.station == station && event.isActive(day) && event.boost > maxBoost) {
                maxBoost = event.boost
            }
        }
        return Math.addExact(BASE_DEMAND_MULTIPLIER, maxBoost)
    }

    fun demandMultiplier(schedule: DemandEventSchedule?, station: Long, now: GameTime): Long =
        demandMultiplier(schedule = schedule, station = station, day = dayIndex(now))

    /**
     * Decision 730: for each station with an active event on [day], chooses the
     * event with the largest boost (earliest drawn on a tie) and returns only
     * those that carry explicit opening/closing hours.
     */
    fun timedDemandEvents(schedule: DemandEventSchedule?, day: Long): Map<Long, DemandEvent> {
        if (schedule == null) return emptyMap()
        val largest = LinkedHashMap<Long, DemandEvent>()
        for (event in schedule.events) {
            if (!event.isActive(day)) continue
            val kept = largest[event.station]
            if (kept != null && kept.boost >= event.boost) continue
            largest[event.station] = event
        }
        return largest.filterValues { it.opens != null }
    }

    /**
     * The extra trips an event of [boost] thousandths brings within [trips]:
     * `trips - roundHalfUp(trips / (1 + boost))` (`GameWorld.eventShare(of:boost:)`).
     */
    fun eventShare(trips: Long, boost: Long): Long {
        val multiplier = Math.addExact(BASE_DEMAND_MULTIPLIER, boost)
        val base = Math.addExact(Math.multiplyExact(trips, BASE_DEMAND_MULTIPLIER), multiplier / 2L) / multiplier
        return Math.subtractExact(trips, base)
    }

    // endregion

    // region Station weighting, venues and midnight progression

    /**
     * Station selection weights for positive-demand stations in [flows]: every
     * station in the busiest fifth (including ties at the cutoff) weighs 10x
     * its daily trips; the rest weigh 1x. Preserves the order of [flows].
     */
    fun stationTrafficWeights(flows: List<DemandEventStationFlow>): List<Long> {
        if (flows.isEmpty()) return emptyList()
        val ranked = flows.sortedWith(
            compareByDescending<DemandEventStationFlow> { it.dailyTrips }.thenBy { it.station },
        )
        val busiest = ranked[(ranked.size + 4) / 5 - 1].dailyTrips
        return flows.map { flow ->
            val factor = if (flow.dailyTrips >= busiest) BUSIEST_FIFTH_WEIGHT else NORMAL_STATION_WEIGHT
            Math.multiplyExact(flow.dailyTrips, factor)
        }
    }

    /**
     * Nearest eligible passenger stations within [VENUE_AND_FESTIVAL_REACH] of
     * [point], up to [STATIONS_PER_FESTIVAL_SITE], ordered by `(squaredDistance, station)`.
     */
    fun festivalStations(near: CatalogPlanPoint, stations: List<DemandEventStationSite>): List<Long> {
        val limit = Math.multiplyExact(VENUE_AND_FESTIVAL_REACH, VENUE_AND_FESTIVAL_REACH)
        val found = ArrayList<Pair<Long, Long>>()
        for (site in stations) {
            if (!site.acceptsPassengers || !site.hasPassengerLineCalling) continue
            val dx = Math.subtractExact(site.point.x, near.x)
            val dy = Math.subtractExact(site.point.y, near.y)
            val squared = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
            if (squared <= limit) {
                found.add(site.station to squared)
            }
        }
        found.sortWith(compareBy<Pair<Long, Long>> { it.second }.thenBy { it.first })
        return found.take(STATIONS_PER_FESTIVAL_SITE).map { it.first }
    }

    /** Nearest eligible passenger station within reach of [venue], or `null`. */
    fun eventVenueStation(venue: EventVenue, stations: List<DemandEventStationSite>): Long? =
        festivalStations(near = venue.point, stations = stations).firstOrNull()

    /**
     * Draws a reached venue matching [kind] weighted by seat count, or `null`
     * when no eligible venue is reached by a passenger line.
     */
    fun drawEventVenue(
        schedule: DemandEventSchedule,
        kind: DemandEventKind,
        draw: Long,
        stations: List<DemandEventStationSite>,
    ): DemandEventVenueHit? {
        val reached = schedule.venues.mapNotNull { venue ->
            if (!venueHolds(venue.kind, kind)) return@mapNotNull null
            val station = eventVenueStation(venue, stations) ?: return@mapNotNull null
            DemandEventVenueHit(venue = venue, station = station)
        }
        if (reached.isEmpty()) return null
        val totalSeats = reached.fold(0L) { acc, entry -> Math.addExact(acc, entry.venue.seats) }
        var pick = schedule.roll("event.$draw.venue", 0L..(totalSeats - 1L))
        for (entry in reached) {
            if (pick < entry.venue.seats) return entry
            pick -= entry.venue.seats
        }
        return reached.first()
    }

    /** Named festival events announced at midnight beginning game day [day]. */
    fun namedFestivalEvents(
        day: Long,
        sites: List<FestivalSite>,
        stations: List<DemandEventStationSite>,
    ): List<DemandEvent> {
        val events = ArrayList<DemandEvent>()
        for (site in sites) {
            val start = Math.addExact(day, site.kind.notice)
            if (!site.kind.startsOn(start)) continue
            for (station in festivalStations(near = site.point, stations = stations)) {
                events.add(
                    DemandEvent(
                        kind = DemandEventKind.FESTIVAL,
                        station = station,
                        announced = day,
                        start = start,
                        end = Math.addExact(start, site.kind.days),
                        boost = festivalBoost(site.kind),
                        festival = site.kind,
                    ),
                )
            }
        }
        return events
    }

    /**
     * Draws the event for `schedule.draws` on game day [day], or returns `null`
     * when no station has positive daily demand.
     */
    fun drawDemandEvent(
        schedule: DemandEventSchedule,
        day: Long,
        stationFlows: List<DemandEventStationFlow>,
        venueStations: List<DemandEventStationSite> = emptyList(),
    ): DemandEvent? {
        val draw = schedule.draws
        val flows = stationFlows.filter { it.dailyTrips > 0L }
        if (flows.isEmpty()) return null
        val kind = if (schedule.roll("event.$draw.kind", 0L..1L) == 0L) {
            DemandEventKind.EXHIBITION
        } else {
            DemandEventKind.CROWD_SURGE
        }
        val held = drawEventVenue(schedule = schedule, kind = kind, draw = draw, stations = venueStations)
        val weights = stationTrafficWeights(flows)
        val totalWeight = weights.fold(0L, Math::addExact)
        var pick = schedule.roll("event.$draw.station", 0L..(totalWeight - 1L))
        var station = flows.first().station
        for (index in weights.indices) {
            val weight = weights[index]
            if (pick < weight) {
                station = flows[index].station
                break
            }
            pick -= weight
        }
        if (held != null) {
            station = held.station
        }
        val start = Math.addExact(day, schedule.roll("event.$draw.wait", WAIT_MIN_DAYS..WAIT_MAX_DAYS))
        val days = if (kind == DemandEventKind.EXHIBITION) {
            schedule.roll("event.$draw.days", EXHIBITION_MIN_DAYS..EXHIBITION_MAX_DAYS)
        } else {
            schedule.roll("event.$draw.days", CROWD_SURGE_MIN_DAYS..CROWD_SURGE_MAX_DAYS)
        }
        val boost = if (kind == DemandEventKind.EXHIBITION) {
            schedule.roll("event.$draw.boost", EXHIBITION_MIN_BOOST..EXHIBITION_MAX_BOOST)
        } else {
            schedule.roll("event.$draw.boost", CROWD_SURGE_MIN_BOOST..CROWD_SURGE_MAX_BOOST)
        }
        val end = Math.addExact(start, days)
        if (kind != DemandEventKind.CROWD_SURGE) {
            return DemandEvent(
                kind = kind,
                station = station,
                announced = day,
                start = start,
                end = end,
                boost = boost,
                venue = held?.venue?.id,
            )
        }
        val opens = CROWD_SURGE_FIRST_OPEN_MINUTE +
            HALF_HOUR_MINUTES * schedule.roll("event.$draw.opens", 0L..CROWD_SURGE_OPEN_STEPS)
        val closes = opens + CROWD_SURGE_MIN_DURATION_MINUTES +
            HALF_HOUR_MINUTES * schedule.roll("event.$draw.hours", 0L..CROWD_SURGE_DURATION_STEPS)
        return DemandEvent(
            kind = kind,
            station = station,
            announced = day,
            start = start,
            end = end,
            boost = boost,
            opens = opens,
            closes = closes,
            venue = held?.venue?.id,
        )
    }

    /**
     * Advances [schedule] across midnight into game day [day]
     * (`GameWorld.startDemandEventDay(_:)`): removes finished events, announces
     * scenario and named festivals within the 64-event cap, and performs the
     * next deterministic draw when `nextDraw <= day` and `draws < MAXIMUM_DRAWS`.
     */
    fun startDemandEventDay(
        schedule: DemandEventSchedule?,
        day: Long,
        stationFlows: List<DemandEventStationFlow>,
        existingStations: Set<Long> = stationFlows.mapTo(LinkedHashSet()) { it.station },
        scenario: DemandEventScenarioContext? = null,
        venueStations: List<DemandEventStationSite> = emptyList(),
    ): DemandEventSchedule? {
        if (schedule == null) return null
        val events = schedule.events.filterTo(ArrayList()) { it.end > day }
        if (scenario != null) {
            for (festival in scenario.events) {
                if (festival.station !in existingStations) continue
                val start = Math.addExact(day, festival.notice)
                val isStart = festival.follows?.startsOn(start) ?: (dayOfYear(start) == festival.dayOfYear)
                if (start <= scenario.startDay || !isStart || events.size >= DemandEventSchedule.MAXIMUM_EVENTS) continue
                events.add(
                    DemandEvent(
                        kind = DemandEventKind.FESTIVAL,
                        station = festival.station,
                        announced = day,
                        start = start,
                        end = Math.addExact(start, festival.days),
                        boost = festival.boost,
                    ),
                )
            }
        }
        for (event in namedFestivalEvents(day = day, sites = schedule.sites, stations = venueStations)) {
            if (events.size < DemandEventSchedule.MAXIMUM_EVENTS) {
                events.add(event)
            }
        }
        var nextDraw = schedule.nextDraw
        var draws = schedule.draws
        // Decision 2606: with as many events as a save holds, the draw waits for the first day one is over.
        if (nextDraw <= day && draws < DemandEventSchedule.MAXIMUM_DRAWS && events.size < DemandEventSchedule.MAXIMUM_EVENTS) {
            drawDemandEvent(
                schedule = schedule,
                day = day,
                stationFlows = stationFlows,
                venueStations = venueStations,
            )?.let(events::add)
            val stations = stationFlows.count { it.dailyTrips > 0L }.toLong()
            val gap = schedule.roll("gap.$draws", GAP_MIN_DAYS..GAP_MAX_DAYS)
            val step = maxOf(1L, gap / maxOf(1L, stations / STATIONS_PER_CADENCE_STEP))
            nextDraw = Math.addExact(day, step)
            draws = Math.addExact(draws, 1L)
        }
        return schedule.copy(events = events, nextDraw = nextDraw, draws = draws)
    }

    // endregion

    // region Validation

    /**
     * Returns why [schedule] breaks a save invariant on game day [day], or
     * `null` when valid (`GameWorld.demandEventProblem()`).
     */
    fun demandEventProblem(
        schedule: DemandEventSchedule?,
        day: Long,
        existingStations: Set<Long>,
        bounds: CatalogWorldBounds,
    ): String? {
        if (schedule == null) return null
        if (schedule.draws !in 0L..DemandEventSchedule.MAXIMUM_DRAWS || schedule.events.size > DemandEventSchedule.MAXIMUM_EVENTS) {
            return "The demand events are out of range."
        }
        if (
            schedule.sites.size > DemandEventSchedule.MAXIMUM_SITES ||
            schedule.sites.mapTo(HashSet()) { it.kind }.size != schedule.sites.size ||
            !schedule.sites.all { containsPoint(bounds, it.point) }
        ) {
            return "A festival place is out of range."
        }
        if (
            schedule.venues.size > MAXIMUM_VENUES ||
            schedule.venues.mapTo(HashSet()) { it.id }.size != schedule.venues.size ||
            !schedule.venues.all { isVenueValid(it) && containsPoint(bounds, it.point) }
        ) {
            return "An event venue is out of range."
        }
        for (event in schedule.events) {
            if (!event.isValid || event.station !in existingStations || event.announced > day || day > event.end) {
                return "A demand event is not one the game could have drawn."
            }
        }
        return null
    }

    fun demandEventProblem(
        schedule: DemandEventSchedule?,
        now: GameTime,
        existingStations: Set<Long>,
        bounds: CatalogWorldBounds,
    ): String? = demandEventProblem(
        schedule = schedule,
        day = dayIndex(now),
        existingStations = existingStations,
        bounds = bounds,
    )

    // endregion

    // region JSON codecs for shared festival & venue value types

    internal fun festivalKindFromJson(value: JsonValue): FestivalKind {
        val raw = MultiRegionJson.asText(value)
        return FestivalKind.entries.firstOrNull { it.rawValue == raw }
            ?: throw MultiRegionDecodingException("\"$raw\" is not a FestivalKind.")
    }

    internal fun eventVenueKindFromJson(value: JsonValue): EventVenueKind {
        val raw = MultiRegionJson.asText(value)
        return EventVenueKind.entries.firstOrNull { it.rawValue == raw }
            ?: throw MultiRegionDecodingException("\"$raw\" is not an EventVenueKind.")
    }

    internal fun planPointToJson(point: CatalogPlanPoint): JsonValue = MultiRegionJson.obj(
        "x" to MultiRegionJson.number(point.x),
        "y" to MultiRegionJson.number(point.y),
    )

    internal fun planPointFromJson(value: JsonValue): CatalogPlanPoint {
        val members = MultiRegionJsonObject(value)
        return CatalogPlanPoint(x = members.long("x"), y = members.long("y"))
    }

    internal fun festivalSiteToJson(site: FestivalSite): JsonValue = MultiRegionJson.obj(
        "kind" to MultiRegionJson.text(site.kind.rawValue),
        "point" to planPointToJson(site.point),
    )

    internal fun festivalSiteFromJson(value: JsonValue): FestivalSite {
        val members = MultiRegionJsonObject(value)
        return FestivalSite(
            kind = festivalKindFromJson(members.value("kind")),
            point = planPointFromJson(members.value("point")),
        )
    }

    internal fun eventVenueToJson(venue: EventVenue): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.text(venue.id),
        "kind" to MultiRegionJson.text(venue.kind.rawValue),
        "point" to planPointToJson(venue.point),
        "seats" to MultiRegionJson.number(venue.seats),
    )

    internal fun eventVenueFromJson(value: JsonValue): EventVenue {
        val members = MultiRegionJsonObject(value)
        return EventVenue(
            id = members.text("id"),
            kind = eventVenueKindFromJson(members.value("kind")),
            point = planPointFromJson(members.value("point")),
            seats = members.long("seats"),
        )
    }

    private fun containsPoint(bounds: CatalogWorldBounds, point: CatalogPlanPoint): Boolean =
        point.x in 0L until bounds.width && point.y in 0L until bounds.height

    // endregion
}
