package io.github.a91453.railwaygame

/*
 * Decision 2149 (iOS decision 768, EVENT-VENUES): real stadiums, arenas,
 * concert halls and exhibition halls where crowd surges and exhibitions are
 * held once a passenger line calls near them, a 1:1 port of GameCore's
 * `Passenger/EventVenues.swift`.
 *
 * Reuses [EventVenueKind], [EventVenue], [CatalogPlanPoint],
 * [CatalogWorldBounds], [SeedDraw], [MultiRegionJson],
 * [TaiwanFestivalDemandEventKind], [TaiwanFestivalWorld] and
 * [TaiwanFestivalsEngine] already in this package. Pure values and whole
 * numbers only: what Swift does to `GameWorld` in place (`setEventVenues`),
 * this answers as a new list of venues. GameCore stays the one authority for
 * a world's venues; nothing in the app reads this engine yet. Where Swift
 * traps on overflow, this throws [ArithmeticException]. Change iOS first: the
 * unit tests lock the Swift source directly.
 */

/** The part of `DemandEventSchedule` read by [EventVenuesEngine.drawEventVenue]. */
internal data class EventVenueSchedule(
    val seed: UInt,
    val venues: List<EventVenue> = emptyList(),
) {
    /** A whole number in [range], from the FNV-1a 32-bit hash of `"$seed|$key"`. */
    fun roll(key: String, range: LongRange): Long = SeedDraw(seed).roll(key, range)
}

/** A drawn event venue and the nearest eligible station serving it. */
internal data class EventVenueDraw(
    val venue: EventVenue,
    val station: Long,
)

/**
 * Pure 1:1 port of GameCore's `Passenger/EventVenues.swift`: venue kind
 * matching, validation, `setEventVenues`, nearest station lookup, and
 * seat-weighted deterministic venue drawing.
 */
internal object EventVenuesEngine {
    /** The most venues a save holds (iOS `EventVenue.maximumCount`). */
    const val MAXIMUM_COUNT: Int = 64

    /** The most seats a venue holds (iOS `EventVenue.maximumSeats`). */
    const val MAXIMUM_SEATS: Long = 200_000L

    /** The most UTF-8 bytes a venue ID may hold (`id.utf8.count <= 64`). */
    const val MAXIMUM_ID_UTF8_BYTES: Int = 64

    /** How near a station is to a venue for its crowd to come there: 1.6 km (iOS `EventVenue.reach`). */
    const val REACH: Long = TaiwanFestivalsEngine.REACH

    /** Whether demand events of [eventKind] are held at a venue of [venueKind] (iOS `EventVenueKind.holds(_:)`). */
    fun holds(venueKind: EventVenueKind, eventKind: TaiwanFestivalDemandEventKind): Boolean = when (venueKind) {
        EventVenueKind.STADIUM, EventVenueKind.ARENA -> eventKind == TaiwanFestivalDemandEventKind.CROWD_SURGE
        EventVenueKind.EXHIBITION_HALL -> eventKind == TaiwanFestivalDemandEventKind.EXHIBITION
    }

    /** Whether [venue] satisfies `EventVenue.isValid`: non-empty ID <= 64 UTF-8 bytes and seats in `1..200_000`. */
    fun isValid(venue: EventVenue): Boolean =
        venue.id.isNotEmpty() &&
            venue.id.encodeToByteArray().size <= MAXIMUM_ID_UTF8_BYTES &&
            venue.seats in 1L..MAXIMUM_SEATS

    // region JSON codecs (iOS `Codable`)

    fun eventVenueKindFromRaw(rawValue: String): EventVenueKind? =
        EventVenueKind.entries.firstOrNull { it.rawValue == rawValue }

    fun eventVenueKindToJson(kind: EventVenueKind): JsonValue = MultiRegionJson.text(kind.rawValue)

    fun eventVenueKindFromJson(json: JsonValue): EventVenueKind {
        val raw = MultiRegionJson.asText(json)
        return eventVenueKindFromRaw(raw) ?: throw MultiRegionDecodingException("\"$raw\" is not an EventVenueKind.")
    }

    fun eventVenueToJson(venue: EventVenue): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.text(venue.id),
        "kind" to eventVenueKindToJson(venue.kind),
        "point" to TaiwanFestivalsEngine.planPointToJson(venue.point),
        "seats" to MultiRegionJson.number(venue.seats),
    )

    fun eventVenueFromJson(json: JsonValue): EventVenue {
        val members = MultiRegionJsonObject(json)
        return EventVenue(
            id = members.text("id"),
            kind = eventVenueKindFromJson(members.value("kind")),
            point = TaiwanFestivalsEngine.planPointFromJson(members.value("point")),
            seats = members.long("seats"),
        )
    }

    // endregion

    // region GameWorld rules

    /**
     * Sets the venues demand events are held at (iOS `GameWorld.setEventVenues(_:)`):
     * returns `null` when demand events are off; leaves out invalid venues,
     * venues outside [bounds], and duplicate keys (the first valid in-bounds
     * entry wins), keeping at most [MAXIMUM_COUNT].
     */
    fun setEventVenues(
        demandEventsEnabled: Boolean,
        bounds: CatalogWorldBounds,
        venues: List<EventVenue>,
    ): List<EventVenue>? {
        if (!demandEventsEnabled) return null
        val kept = ArrayList<EventVenue>()
        val keys = HashSet<String>()
        for (venue in venues) {
            if (!isValid(venue)) continue
            if (venue.point.x !in 0L until bounds.width || venue.point.y !in 0L until bounds.height) continue
            if (kept.size >= MAXIMUM_COUNT || !keys.add(venue.id)) continue
            kept.add(venue)
        }
        return kept
    }

    /** Whether [venues] satisfy the invariants of `GameWorld.demandEventProblem()`. */
    fun areVenuesValid(venues: List<EventVenue>, bounds: CatalogWorldBounds): Boolean =
        venues.size <= MAXIMUM_COUNT &&
            venues.map { it.id }.toSet().size == venues.size &&
            venues.all {
                isValid(it) &&
                    it.point.x in 0L until bounds.width &&
                    it.point.y in 0L until bounds.height
            }

    /**
     * The station nearest [venue], within [REACH], that allows service, has
     * demand, and is called at by a passenger line with trains, or `null`
     * (iOS `GameWorld.eventVenueStation(_:)`).
     */
    fun eventVenueStation(venue: EventVenue, world: TaiwanFestivalWorld): Long? =
        TaiwanFestivalsEngine.festivalStations(near = venue.point, world = world).firstOrNull()

    /**
     * The venue and station an event of [kind] of draw [draw] is held at: one
     * of the venues in [schedule] of its kind a line reaches, drawn by their
     * seats with key `"event.$draw.venue"`, or `null` with none
     * (iOS `GameWorld.drawEventVenue(_:kind:draw:)`).
     */
    fun drawEventVenue(
        schedule: EventVenueSchedule,
        kind: TaiwanFestivalDemandEventKind,
        draw: Long,
        world: TaiwanFestivalWorld,
    ): EventVenueDraw? {
        val reached = ArrayList<EventVenueDraw>()
        for (venue in schedule.venues) {
            if (!holds(venue.kind, kind)) continue
            val station = eventVenueStation(venue, world) ?: continue
            reached.add(EventVenueDraw(venue, station))
        }
        if (reached.isEmpty()) return null
        var totalSeats = 0L
        for (entry in reached) {
            totalSeats = Math.addExact(totalSeats, entry.venue.seats)
        }
        var pick = schedule.roll("event.$draw.venue", 0L..(totalSeats - 1L))
        for (entry in reached) {
            if (pick < entry.venue.seats) return entry
            pick -= entry.venue.seats
        }
        return reached.first()
    }

    // endregion
}
