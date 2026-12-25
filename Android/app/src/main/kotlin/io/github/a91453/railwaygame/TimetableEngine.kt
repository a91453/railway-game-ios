package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of Stage W2a / timetable plan data): the
 * scheduled stop record and timetable validation / cycle-limit rules of
 * `Sources/GameCore/Railway/Timetable.swift`, rule for rule.
 *
 * Reuses `StationID`, `GameTime` (decision 2124) and `MultiRegionJson`
 * (decision 2119). Pure values, exact 64-bit integers; GameCore stays the sole
 * authority for a running game. Change iOS first: the tests lock the Swift
 * source.
 */

/**
 * One stop of a train's timetable (`ScheduledStop`): station, scheduled
 * arrival and departure in whole game seconds, and whether the train reverses
 * as it leaves.
 */
internal data class ScheduledStop(
    val station: StationID,
    val arrival: GameTime,
    val departure: GameTime,
    val reverses: Boolean = false,
) : MultiRegionEncodable {
    /**
     * Encodes `{"arrival", "departure", "station"}` plus `"reverse": true`
     * only when [reverses] is true (sorted keys, matching `ScheduledStop.encode(to:)`).
     */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to station.toJson(),
        "arrival" to MultiRegionJson.number(arrival.seconds),
        "departure" to MultiRegionJson.number(departure.seconds),
        "reverse" to if (reverses) JsonValue.Bool(true) else null,
    )

    companion object {
        /**
         * Whether [stops], in order, has non-decreasing non-negative times
         * starting from second 0 (`ScheduledStop.isTimetable(_:)`).
         */
        fun isTimetable(stops: Iterable<ScheduledStop>): Boolean {
            var earliest = GameTime.ZERO
            for (stop in stops) {
                if (earliest > stop.arrival || stop.arrival > stop.departure) return false
                earliest = stop.departure
            }
            return true
        }

        /**
         * Whether [stops], in order, forms a valid one-shot (`period == null`)
         * or repeating (`period >= 1`) timetable (`ScheduledStop.isTimetable(_:period:)`).
         */
        fun isTimetable(stops: List<ScheduledStop>, period: Long?): Boolean {
            if (!isTimetable(stops)) return false
            if (period == null) return true
            if (stops.isEmpty() || period < 1L) return false
            return stops.last().departure.seconds - stops.first().arrival.seconds <= period
        }

        /**
         * The last cycle whose shifted times all fit in `GameTime`
         * (`ScheduledStop.lastCycle(of:period:)`).
         *
         * Precondition: [stops] and [period] satisfy [isTimetable].
         */
        fun lastCycle(stops: List<ScheduledStop>, period: Long): Long {
            require(isTimetable(stops, period = period)) {
                "lastCycle requires a valid repeating timetable"
            }
            return (Long.MAX_VALUE - stops[stops.size - 1].departure.seconds) / period
        }

        /**
         * Decodes `{"station", "arrival", "departure"}` with optional boolean
         * `"reverse"` (explicit `null` rejected; `0 <= arrival <= departure`
         * enforced), matching `ScheduledStop.init(from:)`.
         */
        fun fromJson(json: JsonValue): ScheduledStop {
            val container = MultiRegionJsonObject(json)
            val stop = ScheduledStop(
                station = StationID.fromJson(container.value("station")),
                arrival = GameTime(container.long("arrival")),
                departure = GameTime(container.long("departure")),
                reverses = if ("reverse" in container.keys) container.bool("reverse") else false,
            )
            if (!isTimetable(listOf(stop))) {
                throw MultiRegionDecodingException("A scheduled stop needs 0 <= arrival <= departure.")
            }
            return stop
        }

        fun fromJson(text: String): ScheduledStop = fromJson(MultiRegionJson.parse(text))
    }
}

/** Companion entry point for timetable validation and cycle queries (`Timetable.swift`). */
internal object TimetableEngine {
    fun isTimetable(stops: Iterable<ScheduledStop>): Boolean = ScheduledStop.isTimetable(stops)

    fun isTimetable(stops: List<ScheduledStop>, period: Long?): Boolean = ScheduledStop.isTimetable(stops, period)

    fun lastCycle(stops: List<ScheduledStop>, period: Long): Long = ScheduledStop.lastCycle(stops, period)
}
