package io.github.a91453.railwaygame

/*
 * Decision 2177 (iOS decisions 34, 328, 506, 534 and 731): the passengers of a
 * station: its demand, the groups waiting there in the order they came, and the
 * counts that account for every passenger released there. A 1:1 port of
 * GameCore's `Passenger/StationPassengers.swift`; its `LineDirection` is
 * decision 2157's [PaxJourneyDirection].
 *
 * Pure values, whole numbers only: what Swift changes in place comes back as a
 * new value. GameCore stays the one authority for a world's passengers, and
 * nothing in the app reads this yet. IDs are their raw values. Where Swift
 * traps this throws. Change iOS first: the tests read the Swift source.
 */

/** The line a trip between two stations takes, and which way along it (iOS `PassengerTrip`). */
internal data class PassengerTrip(val line: Long, val direction: PaxJourneyDirection)

/**
 * Passengers waiting together at a station: they came in the same minute, for
 * the same destination, to take the same line the same way (iOS `WaitingGroup`).
 */
internal data class WaitingGroup(
    val line: Long,
    val direction: PaxJourneyDirection,
    val destination: Long,
    /** The minute they came to the station. */
    val since: GameTime,
    /** How many, at least 1. */
    val count: Long,
    /** The chosen route; `null` for a passenger from an older direct-trip save. */
    val journey: PaxJourney? = null,
    /** When those changing trains can board; `null` when they could at once. */
    val readyAt: GameTime? = null,
) : MultiRegionEncodable {
    val trip: PassengerTrip get() = PassengerTrip(line, direction)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "line" to MultiRegionJson.number(line),
        "direction" to direction.toJson(),
        "destination" to MultiRegionJson.number(destination),
        "since" to MultiRegionJson.number(since.seconds),
        "count" to MultiRegionJson.number(count),
        "journey" to journey?.toJson(),
        "readyAt" to readyAt?.let { MultiRegionJson.number(it.seconds) },
    )

    companion object {
        /** Those of [count] who take [journey]'s current leg. */
        fun of(journey: PaxJourney, since: GameTime, count: Long, readyAt: GameTime? = null): WaitingGroup =
            WaitingGroup(journey.leg.line, journey.leg.direction, journey.leg.to, since, count, journey, readyAt)

        /** Reads a group; that its trip is one its station's lines make is the world's to check. */
        fun fromJson(json: JsonValue): WaitingGroup {
            val members = MultiRegionJsonObject(json)
            val group = WaitingGroup(
                line = members.long("line"),
                direction = members.enum("direction"),
                destination = members.long("destination"),
                since = GameTime(members.long("since")),
                count = members.long("count"),
                journey = members.optional("journey")?.let(PaxJourney::fromJson),
                readyAt = members.optional("readyAt")?.let { GameTime(MultiRegionJson.asLong(it)) },
            )
            if (group.count < 1L) throw MultiRegionDecodingException("A waiting group has at least one passenger.")
            val leg = group.journey?.leg
            if (leg != null && (leg.line != group.line || leg.direction != group.direction || leg.to != group.destination)) {
                throw MultiRegionDecodingException("A waiting group's current journey leg must match its queue.")
            }
            if (group.readyAt != null && (group.readyAt < group.since || group.journey == null)) {
                throw MultiRegionDecodingException("Only a planned transfer may wait until a later time.")
            }
            return group
        }
    }
}

/** The part of a trip still to be released for one destination, in 1/3600ths of a passenger (iOS `DemandRemainder`). */
internal data class DemandRemainder(
    val destination: Long,
    /** 1 to 3599: a remainder of 0 is not kept. */
    val value: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "destination" to MultiRegionJson.number(destination),
        "value" to MultiRegionJson.number(value),
    )

    companion object {
        /** The parts of a passenger a remainder counts (iOS `GameWorld.releaseUnit`). */
        const val RELEASE_UNIT: Long = 3_600L

        fun fromJson(json: JsonValue): DemandRemainder {
            val members = MultiRegionJsonObject(json)
            val remainder = DemandRemainder(members.long("destination"), members.long("value"))
            if (remainder.value !in 1L..<RELEASE_UNIT) throw MultiRegionDecodingException("A remainder is 1 to 3599 3600ths of a passenger.")
            return remainder
        }
    }
}

/**
 * Where every passenger released at a station has gone (iOS `PassengerLedger`):
 * [released] always equals [waiting] + [riding] + [arrived] + [overflowed] +
 * [abandoned] + [gaveUp].
 */
internal data class PassengerLedger(
    val released: Long,
    /** Those from this origin waiting now, at transfer stations too. */
    val waiting: Long,
    val riding: Long = 0L,
    val arrived: Long = 0L,
    /** Those who found the station full when released, and left. */
    val overflowed: Long,
    /** Those whose line or train stopped serving their trip, and left. */
    val abandoned: Long,
    /** How often a train left passengers behind for want of room: refusals, not passengers. */
    val refused: Long = 0L,
    /** Those who waited longer than their patience and left. */
    val gaveUp: Long = 0L,
) {
    companion object {
        val EMPTY = PassengerLedger(released = 0L, waiting = 0L, overflowed = 0L, abandoned = 0L)
    }
}

/** A station's record after some of its passengers were let in, and how many were. */
internal data class StationPassengersAdmission(val record: StationPassengers, val admitted: Long)

/** A station's record after some groups left it, and those groups. */
internal data class StationPassengersDeparture(val record: StationPassengers, val left: List<WaitingGroup>)

/**
 * Everything about the passengers of one station (iOS `StationPassengers`). A
 * station none of this applies to has no record.
 */
@ConsistentCopyVisibility
internal data class StationPassengers private constructor(
    val station: Long,
    val demand: StationDemand?,
    /** First come first: [WaitingGroup.since] never decreases. */
    val waiting: List<WaitingGroup>,
    val released: Long,
    val overflowed: Long,
    val abandoned: Long,
    /** Passengers from this station who got off at their destination. */
    val arrived: Long,
    /** Refusals at this station, up to [MAXIMUM_RELEASED]. */
    val refused: Long,
    /** Passengers from this station who waited longer than their patience and left. */
    val gaveUp: Long,
    /** By ascending destination. */
    val remainders: List<DemandRemainder>,
    /** How many wait in all, kept with [waiting]. */
    val waitingCount: Long,
    /** The last day a passenger released here was turned away because the station was full. */
    val lastFullDay: Long?,
    /** The days full up to [lastFullDay]: bit k is the day `lastFullDay - k`. 0 when there is none. */
    val fullDays: Long,
) : MultiRegionEncodable {
    /** The record of [station] with nothing in it yet. */
    constructor(station: Long) : this(station, null, emptyList(), 0L, 0L, 0L, 0L, 0L, 0L, emptyList(), 0L, null, 0L)

    /** With what the world sets itself; who waits changes only by the functions below. */
    fun with(
        demand: StationDemand? = this.demand,
        released: Long = this.released,
        overflowed: Long = this.overflowed,
        abandoned: Long = this.abandoned,
        arrived: Long = this.arrived,
        refused: Long = this.refused,
        gaveUp: Long = this.gaveUp,
        remainders: List<DemandRemainder> = this.remainders,
        lastFullDay: Long? = this.lastFullDay,
        fullDays: Long = this.fullDays,
    ): StationPassengers = copy(
        demand = demand, released = released, overflowed = overflowed, abandoned = abandoned, arrived = arrived, refused = refused,
        gaveUp = gaveUp, remainders = remainders, lastFullDay = lastFullDay, fullDays = fullDays,
    )

    /** Records that a passenger was turned away for want of room on [day]. Days only move forward. */
    fun markFull(day: Long): StationPassengers {
        val last = lastFullDay ?: return copy(lastFullDay = day, fullDays = 1L)
        if (day <= last) return this
        val shift = Math.subtractExact(day, last)
        val days = if (shift >= FULL_DAYS_KEPT) 1L else ((fullDays shl shift.toInt()) or 1L) and ((1L shl FULL_DAYS_KEPT.toInt()) - 1L)
        return copy(lastFullDay = day, fullDays = days)
    }

    /**
     * On how many of the [window] days ending on [day] (that day included, at
     * most [FULL_DAYS_KEPT]) a passenger was turned away for want of room.
     */
    fun fullDayCount(day: Long, window: Long): Long {
        val last = lastFullDay ?: return 0L
        if (last > day) return 0L
        require(window >= 0L) { "fullDayCount needs a window of days" }
        return (0L..<minOf(window, FULL_DAYS_KEPT)).count { k ->
            val bit = Math.subtractExact(last, Math.subtractExact(day, k))
            bit in 0L..<FULL_DAYS_KEPT && (fullDays shr bit.toInt()) and 1L == 1L
        }.toLong()
    }

    /** The station's audit, given how many of its passengers wait and ride anywhere. */
    fun ledger(waiting: Long, riding: Long): PassengerLedger =
        PassengerLedger(released, waiting, riding, arrived, overflowed, abandoned, refused, gaveUp)

    /** Whether the record says nothing, and so is not kept. */
    val isEmpty: Boolean get() = demand == null && released == 0L && remainders.isEmpty() && waiting.isEmpty() && refused == 0L

    /** How many of [count] there is room for. */
    private fun admitted(count: Long, capacity: Long): Long = minOf(count, maxOf(0L, Math.subtractExact(capacity, waitingCount)))

    /** With [count] released at [now], [admitted] of them let in and the rest gone. */
    private fun counting(count: Long, admitted: Long, now: GameTime): StationPassengers {
        val counted = copy(
            released = Math.addExact(released, count),
            overflowed = Math.addExact(overflowed, Math.subtractExact(count, admitted)),
        )
        return if (admitted < count) counted.markFull(now.seconds / GameTime.SECONDS_PER_DAY) else counted
    }

    /**
     * Releases [count] passengers for [destination] along [trip] at minute
     * [now]: as many as there is room for wait, as one group at the back of the
     * queue, and the rest leave at once.
     */
    fun release(count: Long, destination: Long, trip: PassengerTrip, now: GameTime, capacity: Long = CAPACITY): StationPassengers {
        val admitted = admitted(count, capacity)
        if (admitted <= 0L) return counting(count, admitted, now)
        val group = WaitingGroup(trip.line, trip.direction, destination, now, admitted)
        return copy(waiting = waiting + group, waitingCount = Math.addExact(waitingCount, admitted)).counting(count, admitted, now)
    }

    /** The same along [journey], joining those who already wait for the same journey from the same minute. */
    fun release(count: Long, journey: PaxJourney, now: GameTime, capacity: Long = CAPACITY): StationPassengers {
        val admitted = admitted(count, capacity)
        if (admitted <= 0L) return counting(count, admitted, now)
        return enqueue(WaitingGroup.of(journey, now, admitted)).counting(count, admitted, now)
    }

    /**
     * Lets in those of [count] there is room for who come from another service.
     * Their release and what becomes of them stay on their first station's ledger.
     */
    fun enqueueTransfer(count: Long, journey: PaxJourney, now: GameTime, readyAt: GameTime, capacity: Long = CAPACITY): StationPassengersAdmission {
        val admitted = admitted(count, capacity)
        if (admitted <= 0L) return StationPassengersAdmission(this, 0L)
        return StationPassengersAdmission(enqueue(WaitingGroup.of(journey, now, admitted, readyAt)), admitted)
    }

    private fun enqueue(group: WaitingGroup): StationPassengers {
        // The queue is in the order of `since`, so only the groups of the same
        // minute, found by halving, are looked at (iOS decision 328).
        var low = 0
        var high = waiting.size
        while (low < high) {
            val middle = (low + high) / 2
            if (waiting[middle].since < group.since) low = middle + 1 else high = middle
        }
        val total = Math.addExact(waitingCount, group.count)
        val queue = waiting.toMutableList()
        var end = low
        while (end < queue.size && queue[end].since == group.since) {
            if (queue[end].copy(count = group.count) == group) {
                queue[end] = queue[end].copy(count = Math.addExact(queue[end].count, group.count))
                return copy(waiting = queue, waitingCount = total)
            }
            end += 1
        }
        // Before the first of the minute for a later destination.
        var first = low
        while (first < end && queue[first].destination <= group.destination) first += 1
        queue.add(first, group)
        return copy(waiting = queue, waitingCount = total)
    }

    /** With only [kept] of the groups waiting, now that [left] have gone. */
    private fun leaving(kept: List<WaitingGroup>, left: List<WaitingGroup>) = StationPassengersDeparture(
        copy(waiting = kept, waitingCount = Math.subtractExact(waitingCount, left.fold(0L) { sum, group -> Math.addExact(sum, group.count) })),
        left,
    )

    /** Removes the groups [isServed] refuses. The world credits their first stations. */
    fun abandonGroups(isServed: (WaitingGroup) -> Boolean): StationPassengersDeparture {
        val (kept, left) = waiting.partition(isServed)
        return leaving(kept, left)
    }

    /** With the groups waiting for [line] taking it the other way along its stops, as it has been reversed. */
    fun reverseDirections(line: Long): StationPassengers = copy(
        waiting = waiting.map { group ->
            group.copy(
                direction = if (group.line == line) group.direction.opposite else group.direction,
                journey = group.journey?.reversingDirections(line),
            )
        },
    )

    /** With the journeys as they are once [line]'s pattern [pattern] is gone; the groups that still needed it leave. */
    fun reindexJourneys(line: Long, pattern: Long): StationPassengersDeparture {
        val kept = ArrayList<WaitingGroup>()
        val left = ArrayList<WaitingGroup>()
        for (group in waiting) {
            val journey = group.journey
            val updated = journey?.reindexed(line, pattern, riding = false)
            if (journey != null && updated == null) left += group else kept += group.copy(journey = updated)
        }
        return leaving(kept, left)
    }

    /**
     * Takes `counts[i]` passengers out of the group at index `i` of [waiting],
     * as they board a train. A group left with none goes; the others keep their
     * order and their minute.
     */
    fun board(counts: Map<Int, Long>): StationPassengers {
        var total = 0L
        val kept = ArrayList<WaitingGroup>()
        waiting.forEachIndexed { index, group ->
            val taken = counts[index] ?: 0L
            total = Math.addExact(total, taken)
            if (taken < group.count) kept += group.copy(count = Math.subtractExact(group.count, taken))
        }
        return copy(waiting = kept, waitingCount = Math.subtractExact(waitingCount, total))
    }

    /** Adds [count] refusals, stopping at [MAXIMUM_RELEASED]. */
    fun refuse(count: Long): StationPassengers = copy(refused = minOf(MAXIMUM_RELEASED, Math.addExact(refused, count)))

    /**
     * Replaces the remainders for the destinations of [updates] (by ascending
     * destination) with theirs; a value of 0 drops one. The others stay.
     */
    fun updateRemainders(updates: List<DemandRemainder>): StationPassengers {
        val merged = ArrayList<DemandRemainder>()
        var next = 0
        fun take() {
            if (updates[next].value != 0L) merged += updates[next]
            next += 1
        }
        for (kept in remainders) {
            while (next < updates.size && updates[next].destination < kept.destination) take()
            if (next < updates.size && updates[next].destination == kept.destination) take() else merged += kept
        }
        while (next < updates.size) take()
        return copy(remainders = merged)
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "demand" to demand?.toJson(),
        "waiting" to MultiRegionJson.array(waiting),
        "released" to MultiRegionJson.number(released),
        "overflowed" to MultiRegionJson.number(overflowed),
        "abandoned" to MultiRegionJson.number(abandoned),
        "arrived" to arrived.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "refused" to refused.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "gaveUp" to gaveUp.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "remainders" to MultiRegionJson.array(remainders),
        "lastFullDay" to lastFullDay?.let(MultiRegionJson::number),
        // Only the last full day: left out, as before iOS decision 534.
        "fullDays" to fullDays.takeIf { it > 1L }?.let(MultiRegionJson::number),
    )

    companion object {
        /** How many days [fullDays] remembers. */
        const val FULL_DAYS_KEPT: Long = 8L

        /** The most passengers waiting at a station not expanded. */
        const val CAPACITY: Long = 4_000L

        /** The most any station holds: its last expansion's (iOS `StationExpansion.hall`) and the most its links add (decision 1854). */
        const val MAXIMUM_CAPACITY: Long = 16_000L + UndergroundRules.MAXIMUM_LINK_CAPACITY

        /** The most passengers a save may say were ever released at a station. */
        const val MAXIMUM_RELEASED: Long = 1L shl 62

        /**
         * Reads a station's passengers. Refuses counts that are negative or
         * account for more passengers than were released, more waiting than any
         * station holds, groups or remainders out of order or twice, and a
         * record with nothing in it. That the station, lines and destinations
         * exist, and that the groups fit the world, is the world's to check.
         */
        fun fromJson(json: JsonValue): StationPassengers {
            val members = MultiRegionJsonObject(json)
            // A null one is refused, not read as missing.
            fun count(key: String): Long = if (key in members.keys) members.long(key) else 0L
            fun optional(key: String): Long? = members.optional(key)?.let(MultiRegionJson::asLong)

            val waiting = members.list("waiting", WaitingGroup::fromJson)
            val lastFullDay = optional("lastFullDay")
            val record = StationPassengers(
                station = members.long("station"),
                demand = if ("demand" in members.keys) StationDemand.fromJson(members.value("demand")) else null,
                waiting = waiting,
                released = members.long("released"),
                overflowed = members.long("overflowed"),
                abandoned = members.long("abandoned"),
                arrived = count("arrived"),
                refused = count("refused"),
                gaveUp = optional("gaveUp") ?: 0L,
                remainders = members.list("remainders", DemandRemainder::fromJson),
                waitingCount = waitingCount(waiting),
                lastFullDay = lastFullDay,
                // A save before iOS decision 534 knows only its last full day.
                fullDays = optional("fullDays") ?: if (lastFullDay == null) 0L else 1L,
            )
            record.problem()?.let { throw MultiRegionDecodingException("Station ${record.station}: $it") }
            return record
        }

        /** How many wait in all, or -1 when it is more than any station holds: each is checked before it is added. */
        private fun waitingCount(waiting: List<WaitingGroup>): Long {
            if (waiting.size > MAXIMUM_CAPACITY || waiting.any { it.count > MAXIMUM_CAPACITY }) return -1L
            return waiting.sumOf { it.count }.takeIf { it <= MAXIMUM_CAPACITY } ?: -1L
        }
    }

    /** What a save may not say of a station, or `null`. */
    private fun problem(): String? {
        if (waitingCount < 0L) return "more passengers wait than the station holds."
        val inOrder = waiting.zipWithNext().all { (a, b) ->
            a.since < b.since || a.since == b.since &&
                (a.destination < b.destination || a.destination == b.destination && (a.journey != null || b.journey != null))
        }
        if (!inOrder) return "waiting groups must be in the order they came."
        if (waiting.distinctBy { it.copy(count = 1L) }.size != waiting.size) return "a waiting journey must not be repeated."
        if (listOf(released, overflowed, abandoned, arrived, refused, gaveUp).any { it < 0L }) return "counts cannot be negative."
        if (released > MAXIMUM_RELEASED) return "more passengers released than a station can count."
        if (refused > MAXIMUM_RELEASED) return "more refusals than a station can count."
        // Taken off what was released one at a time, so nothing overflows.
        val waitingFromHere = waiting.filter { (it.journey?.origin ?: station) == station }.sumOf { it.count }
        var unaccounted = released
        for (count in listOf(overflowed, abandoned, gaveUp, arrived, waitingFromHere)) {
            if (count > unaccounted) return "more passengers are accounted for than were released."
            unaccounted -= count
        }
        if (lastFullDay != null) {
            if (lastFullDay < 0L || overflowed <= 0L) return "a station that never turned anyone away has no full day."
            if (fullDays and 1L != 1L || fullDays >= 1L shl FULL_DAYS_KEPT.toInt()) {
                return "the full days must include the last one and no more than are kept."
            }
        } else if (fullDays != 0L) {
            return "full days with no last full day."
        }
        if (!remainders.zipWithNext().all { (a, b) -> a.destination < b.destination }) {
            return "remainders must be listed once each, by ascending destination."
        }
        return if (isEmpty) "a record with nothing in it is not saved." else null
    }
}
