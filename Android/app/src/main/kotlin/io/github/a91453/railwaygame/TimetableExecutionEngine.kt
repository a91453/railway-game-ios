package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of ARCHITECTURE decision 58 and Stage S5):
 * authoritative active timetable service execution state, a 1:1 port of
 * `Sources/GameCore/Railway/TimetableExecution.swift`.
 *
 * `stop` is an index into the train's timetable, `cycle` counts whole repeating
 * periods since the first cycle. `fits(...)` validates structural consistency
 * without a map; `toJson()` / `fromJson(...)` preserve Swift's exact wire
 * format (omitting `"cycle"` when 0, rejecting explicit `null`, negative
 * indices/cycles, and unknown phases).
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** One scheduled stop of a train (`ScheduledStop`), as read by [TimetableExecution.fits]. */
internal data class TimetableExecStop(
    val station: Long,
    val arrival: GameTime,
    val departure: GameTime,
    val reverses: Boolean = false,
)

/** Movement state of a train (`TrainMovement`), as read by [TimetableExecution.fits]. */
internal data class TimetableExecMovement(
    val rate: Long = 0L,
    val cursor: Int = 0,
    val edges: List<Long> = emptyList(),
    val end: Long? = null,
) {
    /** The edges not yet entered, in order (`TrainMovement.remainingEdges`). */
    val remainingEdges: List<Long>
        get() = if (edges.isEmpty() || cursor >= edges.size) emptyList() else edges.subList(cursor, edges.size)
}

/** How far a train's active timetable service has got (`TimetableExecution`). */
internal sealed interface TimetableExecution : MultiRegionEncodable {
    /** Index into the train's timetable. */
    val stop: Int

    /** Cycle of a repeating timetable (0 for the first cycle or a one-shot timetable). */
    val cycle: Long

    /** Stopped at [stop], leaving no earlier than its scheduled departure in [cycle]. */
    data class WaitingAtStop(
        override val stop: Int,
        override val cycle: Long = 0L,
    ) : TimetableExecution

    /** On the way to [stop] in [cycle]. */
    data class TravellingToStop(
        override val stop: Int,
        override val cycle: Long = 0L,
    ) : TimetableExecution

    /**
     * Whether this execution fits a train with [timetable], [period],
     * [position] and [movement], judged without a map (`TimetableExecution.fits`).
     *
     * Precondition: [timetable] and [period] form a valid timetable
     * (`ScheduledStop.isTimetable(_:period:)`).
     */
    fun fits(
        timetable: List<TimetableExecStop>,
        period: Long?,
        position: TrainPosition?,
        movement: TimetableExecMovement,
    ): Boolean {
        if (stop !in timetable.indices || cycle < 0L || position == null) return false
        if (cycle > 0L) {
            if (period == null || cycle > TimetableExecutionEngine.lastCycle(timetable, period)) return false
        }
        val mayHaveEnded = when (position) {
            is TrainPosition.OnEdge -> movement.remainingEdges.isEmpty() && (movement.end ?: position.offset) == position.offset
        }
        return when (this) {
            is WaitingAtStop -> mayHaveEnded
            is TravellingToStop -> stop >= 1 || cycle >= 1L
        }
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "phase" to MultiRegionJson.text(
            when (this) {
                is WaitingAtStop -> "waiting"
                is TravellingToStop -> "travelling"
            },
        ),
        "stop" to MultiRegionJson.number(stop.toLong()),
        "cycle" to if (cycle > 0L) MultiRegionJson.number(cycle) else null,
    )

    companion object {
        /**
         * Decodes `{"phase": "waiting" | "travelling", "stop": Int, "cycle"?: Int64}`,
         * rejecting explicit `null`, negative indices/cycles, and unknown phases,
         * matching Swift's `TimetableExecution.init(from:)`.
         */
        fun fromJson(json: JsonValue): TimetableExecution {
            val container = MultiRegionJsonObject(json)
            val phase = container.text("phase")
            val stop = container.int("stop")
            val cycle = if ("cycle" in container.keys) container.long("cycle") else 0L
            if (stop < 0) {
                throw MultiRegionDecodingException("A timetable index cannot be negative.")
            }
            if (cycle < 0L) {
                throw MultiRegionDecodingException("A timetable cycle cannot be negative.")
            }
            return when (phase) {
                "waiting" -> WaitingAtStop(stop = stop, cycle = cycle)
                "travelling" -> TravellingToStop(stop = stop, cycle = cycle)
                else -> throw MultiRegionDecodingException("Unknown service phase \"$phase\".")
            }
        }

        fun fromJson(text: String): TimetableExecution = fromJson(MultiRegionJson.parse(text))
    }
}

/** Timetable execution helpers (`TimetableExecution.swift` & `ScheduledStop.lastCycle`). */
internal object TimetableExecutionEngine {
    /**
     * Last cycle of a repeating timetable whose times all fit in a `GameTime`
     * (`ScheduledStop.lastCycle(of:period:)`).
     */
    fun lastCycle(stops: List<TimetableExecStop>, period: Long): Long {
        require(stops.isNotEmpty() && period >= 1L) { "lastCycle requires a non-empty repeating timetable" }
        return Math.subtractExact(Long.MAX_VALUE, stops.last().departure.seconds) / period
    }
}
