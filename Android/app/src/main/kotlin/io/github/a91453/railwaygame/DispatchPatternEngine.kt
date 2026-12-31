package io.github.a91453.railwaygame

/*
 * Decision 2150 (Android port of decision 309): the dispatch pattern rules of
 * `Sources/GameCore/Railway/DispatchPattern.swift`, rule for rule, over plain
 * values.
 *
 * A line's own service can space its trains out evenly, send trains from both
 * ends on independent clocks (when flexible dispatch is enabled), or send them
 * in staggered pairs. Other services and ring lines keep an even headway.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift source.
 */

/** How a line's own service spaces its trains out (`DispatchPattern`, decision 309). */
internal sealed interface DispatchPattern : MultiRegionEncodable {
    /** One headway apart, from whichever end a train stands at. */
    data object Even : DispatchPattern

    /** Each end keeps its own clock; needs flexible dispatch. */
    data object FromBothEnds : DispatchPattern

    /** Trains leave in pairs: the second [minutes] after the first, the next pair two headways after the first. */
    data class Staggered(val minutes: Long) : DispatchPattern

    /** The minutes of a staggered pattern, else `null`. */
    val staggerMinutes: Long?
        get() = (this as? Staggered)?.minutes

    /** Whether a line can have this pattern: any stagger must lie within [STAGGER_RANGE]. */
    val isValid: Boolean
        get() = staggerMinutes?.let { it in STAGGER_RANGE } ?: true

    override fun toJson(): JsonValue = when (this) {
        Even -> MultiRegionJson.obj("kind" to MultiRegionJson.text("even"))
        FromBothEnds -> MultiRegionJson.obj("kind" to MultiRegionJson.text("fromBothEnds"))
        is Staggered -> MultiRegionJson.obj(
            "kind" to MultiRegionJson.text("staggered"),
            "minutes" to MultiRegionJson.number(minutes),
        )
    }

    companion object {
        /** Shortest time between two trains of a line (`ServiceLine.minimumHeadwayMinutes`). */
        const val MINIMUM_HEADWAY_MINUTES: Long = 2L

        /** Allowed stagger interval in minutes (`DispatchPattern.staggerRange`). */
        val STAGGER_RANGE: LongRange = MINIMUM_HEADWAY_MINUTES..30L

        /**
         * Decodes `{"kind": "even"}`, `{"kind": "fromBothEnds"}`, or
         * `{"kind": "staggered", "minutes": n}`. Rejects unknown kinds and any
         * `"minutes"` key (even `null`) on non-staggered patterns; range
         * validity is checked separately via [isValid], matching Swift.
         */
        fun fromJson(json: JsonValue): DispatchPattern {
            val members = MultiRegionJsonObject(json)
            val decoded = when (members.text("kind")) {
                "even" -> Even
                "fromBothEnds" -> FromBothEnds
                "staggered" -> Staggered(members.long("minutes"))
                else -> throw MultiRegionDecodingException("Unknown dispatch pattern.")
            }
            if (decoded.staggerMinutes == null && "minutes" in members.keys) {
                throw MultiRegionDecodingException("Only a staggered pattern has minutes.")
            }
            return decoded
        }
    }
}

/** Which end of its service a train is sent out from (`DispatchEnd`, decision 172). */
internal enum class DispatchEnd {
    FIRST,
    LAST,
}

/** Which way round a ring line runs (`RingDirection`, decision 49). */
internal enum class DispatchPatRingDirection {
    INNER,
    OUTER,
}

/** One dispatch stream of a line (`DispatchStream`). */
internal data class DispatchPatStream(
    val service: Int,
    val direction: DispatchPatRingDirection? = null,
)

/** Planned service level for a stream: train count and headway in minutes. */
internal data class DispatchPatPlannedService(
    val trains: Int,
    val headway: Long,
)

/** The two gaps of a staggered pattern, in minutes. */
internal data class DispatchPatStaggerGaps(
    val short: Long,
    val long: Long,
)

/** A further service pattern on a line, as read by dispatch patterns. */
internal data class DispatchPatPattern(
    val calls: List<Int>,
    val trains: List<Long> = emptyList(),
    val lastDispatch: GameTime? = null,
)

/** A service line snapshot as read by dispatch pattern rules (`ServiceLine`). */
internal data class DispatchPatLine(
    val id: Long,
    val stops: List<Long>,
    val trains: List<Long> = emptyList(),
    val patterns: List<DispatchPatPattern> = emptyList(),
    val isRing: Boolean = false,
    val dispatchPattern: DispatchPattern = DispatchPattern.Even,
    val lastDispatch: GameTime? = null,
    val outerLastDispatch: GameTime? = null,
    val endLastDispatch: GameTime? = null,
    val opensPair: Boolean = false,
) {
    /** Indices into [stops] called at by [ofService] (`ServiceLine.calls(ofService:)`). */
    fun calls(ofService: Int): List<Int> =
        if (ofService == 0) stops.indices.toList() else patterns[ofService - 1].calls

    /** Ring trains assigned to [direction], in ascending order (`ServiceLine.ringTrains(_:)`). */
    fun ringTrains(direction: DispatchPatRingDirection): List<Long> =
        trains.indices
            .filter { (it % 2 == 0) == (direction == DispatchPatRingDirection.INNER) }
            .map { trains[it] }

    /** Trains of [stream], in ascending ID order (`ServiceLine.trains(of:)`). */
    fun trains(of: DispatchPatStream): List<Long> = when (of.direction) {
        null -> if (of.service == 0) trains else patterns[of.service - 1].trains
        else -> ringTrains(of.direction)
    }

    /** When [stream] last sent a train out (`ServiceLine.lastDispatch(of:)`). */
    fun lastDispatch(of: DispatchPatStream): GameTime? = when (of.direction) {
        DispatchPatRingDirection.INNER -> lastDispatch
        DispatchPatRingDirection.OUTER -> outerLastDispatch
        null -> if (of.service == 0) lastDispatch else patterns[of.service - 1].lastDispatch
    }
}

/** A train snapshot as read by [DispatchPatternEngine.trainToFarEnd]. */
internal data class DispatchPatTrain(
    val id: Long,
    val isRunning: Boolean = false,
    val timetableLastStation: Long? = null,
    val stoppedAtStations: Set<Long> = emptySet(),
)

/** Summary of a ready trip from GameCore's `readyTrip(of:on:_:memo:)`. */
internal data class DispatchPatReadyTrip(
    val hasDeadhead: Boolean,
    val fromLastCall: Boolean,
)

/** World flags and trains read by dispatch pattern rules. */
internal data class DispatchPatWorld(
    val flexDispatch: Boolean = false,
    val isTrafficControlEnabled: Boolean = false,
    val trains: List<DispatchPatTrain> = emptyList(),
)

/** Callbacks supplying world-derived planning and traffic-control checks for [DispatchPatternEngine.trainToFarEnd]. */
internal interface DispatchPatContext<Trip> {
    fun plannedService(line: DispatchPatLine, service: Int, at: GameTime): DispatchPatPlannedService?
    fun isDispatchDue(line: DispatchPatLine, stream: DispatchPatStream, at: GameTime, deadhead: Boolean): Boolean
    fun readyTrip(train: DispatchPatTrain, line: DispatchPatLine, service: Int): DispatchPatReadyTrip?
    fun emptyRun(line: DispatchPatLine, train: DispatchPatTrain, to: List<Long>): Trip?
    fun isFirstDepartureHeld(train: DispatchPatTrain, trip: Trip, calling: List<Long>): Boolean
}

/** Selected train index in [DispatchPatWorld.trains] and its empty trip to the far end. */
internal data class DispatchPatFarEndSelection<Trip>(
    val index: Int,
    val trip: Trip,
)

/** The dispatch pattern rules of decision 309 (`DispatchPattern.swift`). */
internal object DispatchPatternEngine {
    /**
     * [time] plus [minutes] whole minutes, or `null` if that does not fit in a
     * [GameTime] (`GameWorld.time(_:plusMinutes:)`).
     */
    fun timePlusMinutes(time: GameTime, minutes: Long): GameTime? {
        val seconds = try {
            Math.multiplyExact(minutes, GameTime.SECONDS_PER_MINUTE)
        } catch (_: ArithmeticException) {
            return null
        }
        val sum = time.seconds + seconds
        val overflow = ((time.seconds xor sum) and (seconds xor sum)) < 0L
        return if (overflow) null else GameTime(sum)
    }

    /**
     * The active pattern of [line]'s [stream] when running [planned]: the
     * line's own on service 0 (non-ring) while at least 2 trains are available
     * (from both ends only with flexible dispatch), else [DispatchPattern.Even].
     */
    fun dispatchPattern(
        world: DispatchPatWorld,
        line: DispatchPatLine,
        stream: DispatchPatStream,
        planned: DispatchPatPlannedService,
    ): DispatchPattern {
        if (stream.service != 0 || stream.direction != null || line.dispatchPattern == DispatchPattern.Even ||
            minOf(planned.trains, line.trains.size) < 2
        ) {
            return DispatchPattern.Even
        }
        if (line.dispatchPattern == DispatchPattern.FromBothEnds && !world.flexDispatch) {
            return DispatchPattern.Even
        }
        return line.dispatchPattern
    }

    /**
     * Whether [line]'s [stream] keeps an independent clock at each end at [at]
     * (`GameWorld.keepsEndClocks(_:_:at:memo:)`).
     */
    fun keepsEndClocks(
        world: DispatchPatWorld,
        line: DispatchPatLine,
        stream: DispatchPatStream,
        at: GameTime,
        plannedService: (DispatchPatLine, Int, GameTime) -> DispatchPatPlannedService?,
    ): Boolean {
        if (stream.service != 0 || stream.direction != null || line.dispatchPattern != DispatchPattern.FromBothEnds) {
            return false
        }
        val planned = plannedService(line, stream.service, at) ?: return false
        return dispatchPattern(world, line, stream, planned) == DispatchPattern.FromBothEnds
    }

    /**
     * Earliest time [line]'s [stream] running [planned] sends its next train
     * out from [from], or `null` when no prior dispatch holds it back
     * (`GameWorld.nextDispatch(of:_:from:planned:)`).
     */
    fun nextDispatch(
        world: DispatchPatWorld,
        line: DispatchPatLine,
        stream: DispatchPatStream,
        from: DispatchEnd,
        planned: DispatchPatPlannedService,
    ): GameTime? = when (val pattern = dispatchPattern(world, line, stream, planned)) {
        DispatchPattern.Even ->
            line.lastDispatch(stream)?.let { timePlusMinutes(it, planned.headway) }

        DispatchPattern.FromBothEnds -> {
            val trains = minOf(planned.trains, line.trains.size).toLong()
            val share = if (from == DispatchEnd.LAST) trains / 2L else trains - trains / 2L
            val last = if (from == DispatchEnd.LAST) line.endLastDispatch else line.lastDispatch
            last?.let { timePlusMinutes(it, Math.multiplyExact(planned.headway, trains) / share) }
        }

        is DispatchPattern.Staggered -> {
            val gaps = staggerGaps(pattern.minutes, planned.headway)
            line.lastDispatch?.let { timePlusMinutes(it, if (line.opensPair) gaps.short else gaps.long) }
        }
    }

    /**
     * The short and long gaps of a staggered pattern at [headway]
     * (`GameWorld.staggerGaps(_:headway:)`).
     */
    fun staggerGaps(minutes: Long, headway: Long): DispatchPatStaggerGaps {
        val cycle = Math.multiplyExact(2L, headway)
        val short = maxOf(
            DispatchPattern.MINIMUM_HEADWAY_MINUTES,
            minOf(minutes, Math.subtractExact(cycle, minutes), headway),
        )
        return DispatchPatStaggerGaps(short = short, long = maxOf(short, Math.subtractExact(cycle, short)))
    }

    /**
     * Under [DispatchPattern.FromBothEnds], the train of [line]'s [stream] to
     * run empty to the last stop at [at], or `null` when none is needed or
     * eligible (`GameWorld.trainToFarEnd(of:_:at:memo:)`).
     */
    fun <Trip> trainToFarEnd(
        world: DispatchPatWorld,
        line: DispatchPatLine,
        stream: DispatchPatStream,
        at: GameTime,
        context: DispatchPatContext<Trip>,
    ): DispatchPatFarEndSelection<Trip>? {
        if (!keepsEndClocks(world, line, stream, at, context::plannedService)) return null
        val planned = context.plannedService(line, stream.service, at) ?: return null
        if (!context.isDispatchDue(line, stream, at, deadhead = true)) return null

        val calls = line.calls(stream.service)
        val first = line.stops[calls.first()]
        val last = line.stops[calls.last()]
        val ids = line.trains(stream)
        val atFarEnd = ids.count { id ->
            val train = world.trains.firstOrNull { it.id == id } ?: return@count false
            if (!train.isRunning) last in train.stoppedAtStations else train.timetableLastStation == last
        }
        if (atFarEnd >= minOf(planned.trains, ids.size) / 2) return null

        for (id in ids) {
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val train = world.trains[index]
            val ready = context.readyTrip(train, line, stream.service) ?: continue
            if (ready.hasDeadhead || ready.fromLastCall || first !in train.stoppedAtStations) continue
            val trip = context.emptyRun(line, train, listOf(last)) ?: continue
            if (world.isTrafficControlEnabled && context.isFirstDepartureHeld(train, trip, line.stops)) {
                continue
            }
            return DispatchPatFarEndSelection(index = index, trip = trip)
        }
        return null
    }
}
