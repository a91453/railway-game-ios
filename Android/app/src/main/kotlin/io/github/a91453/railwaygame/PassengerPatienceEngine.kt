package io.github.a91453.railwaygame

/*
 * Decision 2151 (iOS decision 731): passengers who wait too long leave. A 1:1
 * port of GameCore's `Passenger/PassengerPatience.swift`.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as new
 * records. GameCore stays the one authority for a world, and nothing in the
 * app reads this yet. Lines and stations are their IDs' raw values. Where
 * Swift traps on overflow this throws an [ArithmeticException]. Change iOS
 * first: the tests read the Swift source.
 */

/** A chosen route, as far as patience reads it. */
internal data class PaxPatienceJourney(
    /** The station it set out from, whose count its passengers stay on. */
    val origin: Long,
    val destination: Long,
    /** The lines of all its legs, ridden or not. */
    val lines: List<Long>,
)

/** Passengers waiting together at a station (iOS `WaitingGroup`). */
internal data class PaxPatienceGroup(
    val line: Long,
    /** Where they get off this line. */
    val destination: Long,
    /** The minute they came to the station. */
    val since: GameTime,
    val count: Long,
    /** `null` for a direct trip. */
    val journey: PaxPatienceJourney? = null,
    /** When those changing trains can board; `null` when they could at once. */
    val readyAt: GameTime? = null,
)

/** A station's record, as far as patience reads or changes it (iOS `StationPassengers`). */
internal data class PaxPatienceStation(
    val station: Long,
    /** First come first: [PaxPatienceGroup.since] never decreases. */
    val waiting: List<PaxPatienceGroup> = emptyList(),
    /** Those who set out from here, waited too long and left. */
    val gaveUp: Long = 0L,
    val released: Long = 0L,
    val refused: Long = 0L,
    val hasDemand: Boolean = false,
    /** Whether part of a passenger is still to be released here. */
    val hasRemainders: Boolean = false,
) {
    /** Whether the record says nothing, and so is not kept. */
    val isEmpty: Boolean get() = !hasDemand && released == 0L && !hasRemainders && waiting.isEmpty() && refused == 0L
}

/** What patience asks of the world a trip is in. */
internal data class PaxPatienceNetwork(
    /** The stations by the map's edge that bring the outside's trips. */
    val outsideConnections: Set<Long> = emptySet(),
    val highSpeedLines: Set<Long> = emptySet(),
    /** The straight line between two stations, squared, in world units; `null` when one of them is gone. */
    val squaredDistance: (from: Long, to: Long) -> Long?,
)

/** The rules of `PassengerPatience`. */
internal object PassengerPatienceEngine {
    /** How long one on an ordinary trip waits. */
    const val ORDINARY_MINUTES: Long = 40L

    /** How long one on a long trip waits. */
    const val LONG_MINUTES: Long = 90L

    /** From this straight-line distance (20 km, in world units) a trip is a long one. */
    const val LONG_DISTANCE: Long = 20_000L * 64L

    fun minutes(longTrip: Boolean): Long = if (longTrip) LONG_MINUTES else ORDINARY_MINUTES

    /**
     * Whether the trip [group], waiting at [station], is on is a long one: it
     * goes beyond the map, rides a high-speed line, or starts and ends at least
     * [LONG_DISTANCE] apart.
     */
    fun isLongTrip(group: PaxPatienceGroup, station: Long, network: PaxPatienceNetwork): Boolean {
        val origin = group.journey?.origin ?: station
        val destination = group.journey?.destination ?: group.destination
        if ((origin in network.outsideConnections) != (destination in network.outsideConnections)) return true
        if ((group.journey?.lines ?: listOf(group.line)).any { it in network.highSpeedLines }) return true
        val squared = network.squaredDistance(origin, destination) ?: return false
        return squared >= LONG_DISTANCE * LONG_DISTANCE
    }

    /**
     * [stations] after whole minute [now]: with [enabled], every group still
     * waiting its patience after it could first board has left, counted at the
     * station it set out from.
     */
    fun sendImpatientAway(
        stations: List<PaxPatienceStation>,
        now: GameTime,
        enabled: Boolean,
        network: PaxPatienceNetwork,
    ): List<PaxPatienceStation> {
        if (!enabled) return stations
        val gaveUp = mutableMapOf<Long, Long>()
        val left = stations.map { record ->
            // Nobody can board before they came: a station whose first group
            // came within the shortest patience has nobody to send away.
            val first = record.waiting.firstOrNull()
            if (first == null || !hasWaited(first.since, ORDINARY_MINUTES, now)) return@map record
            val (leaving, staying) = record.waiting.partition { group ->
                val since = maxOf(group.since, group.readyAt ?: group.since)
                hasWaited(since, minutes(isLongTrip(group, record.station, network)), now)
            }
            for (group in leaving) gaveUp.merge(group.journey?.origin ?: record.station, group.count, Math::addExact)
            record.copy(waiting = staying)
        }
        if (gaveUp.isEmpty()) return stations
        // One record a station; an origin without one is not counted, as in Swift.
        return left
            .map { record -> gaveUp[record.station]?.let { record.copy(gaveUp = Math.addExact(record.gaveUp, it)) } ?: record }
            .filterNot { it.isEmpty }
    }

    private fun hasWaited(since: GameTime, minutes: Long, now: GameTime): Boolean =
        Math.subtractExact(now.seconds, since.seconds) >= minutes * GameTime.SECONDS_PER_MINUTE
}
