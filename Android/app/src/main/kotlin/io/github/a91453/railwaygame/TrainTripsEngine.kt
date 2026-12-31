package io.github.a91453.railwaygame

/*
 * Decision 2181 (Android port of decision 223, point 5, and 288): the trip log,
 * `Sources/GameCore/Railway/TrainTrips.swift`, rule for rule: each train's trips
 * of today and yesterday, the times it kept at every call and the share of the
 * fares its line was given for the riders it took on. A record only: no rule
 * reads it.
 *
 * Pure values, whole numbers only: GameCore stays the one authority for a
 * running game, and nothing in the app reads this yet. Swift writes the log in
 * the world; here every rule takes a [TrainTripsLog] and returns the log after
 * it. A train is decision 2153's [EmptyRunPlatTrain]. Where Swift stops on an
 * overflow this throws [ArithmeticException]. Change iOS first: the tests lock
 * the Swift source.
 */

/** A call a trip made: when the train arrived there, and when it left, `null` while it is still there (iOS `TripCall`). */
internal data class TripCall(val station: Long, val arrival: GameTime, val departure: GameTime? = null) : MultiRegionEncodable {
    /** `[station, arrival]` or `[station, arrival, departure]`. */
    override fun toJson(): JsonValue = MultiRegionJson.numbers(listOfNotNull(station, arrival.seconds, departure?.seconds))

    companion object {
        fun fromJson(json: JsonValue): TripCall {
            val parts = MultiRegionJson.list(json, MultiRegionJson::asLong)
            if (parts.size !in 2..3) {
                throw MultiRegionDecodingException("A trip's call has a station, an arrival and at most a departure.")
            }
            return TripCall(parts[0], GameTime(parts[1]), parts.getOrNull(2)?.let(::GameTime))
        }

        fun fromJson(text: String): TripCall = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * One trip of a train, from the first call of its timetable to the last (iOS
 * `TrainTrip`): opened when the train is sent out, closed when it arrives at its
 * last call or its service stops on the way.
 */
internal data class TrainTrip(
    val train: Long,
    /** The line the train ran the trip for, or `null` for a train's own timetable. */
    val line: Long?,
    val from: Long,
    val to: Long,
    /** When the timetable had it leave its first call. */
    val scheduledDeparture: GameTime,
    /** When the timetable had it arrive at its last call. */
    val scheduledArrival: GameTime,
    /** Whether it was an empty run, or into or out of a depot. */
    val isDeadhead: Boolean,
    /** The calls it has made, in order, the first when it was sent out; never empty. */
    val calls: List<TripCall>,
    /** When it arrived at its last call or, interrupted, when its service stopped; `null` while it runs. */
    val arrival: GameTime? = null,
    /** Whether its service stopped before it reached its last call. */
    val isInterrupted: Boolean = false,
    /** The share of the fares its line was given for the riders it took on. */
    val fare: Money = Money.ZERO,
    /** How many got on. */
    val boarded: Long = 0,
) : MultiRegionEncodable {
    /** When it was sent out: its arrival at its first call. */
    val sentOut: GameTime get() = calls[0].arrival

    /** When it actually left its first call, or `null` until it has. */
    val departure: GameTime? get() = calls[0].departure

    /** Whether it still runs. */
    val isRunning: Boolean get() = arrival == null

    /**
     * How late it arrived at its last call, in seconds, negative when early;
     * `null` while it runs or for an interrupted trip.
     */
    val delay: Long?
        get() = if (arrival == null || isInterrupted) null else EmptyRunPlatformsEngine.gap(from = scheduledArrival, to = arrival)

    /** Whether it arrived more than [LineAccountsEngine.PUNCTUAL_SECONDS] late; `null` as for [delay]. */
    val isLate: Boolean? get() = delay?.let { it > LineAccountsEngine.PUNCTUAL_SECONDS }

    /**
     * Whether the record is well formed: its first call is where it starts, its
     * takings are within what the accounts hold, and its calls follow one
     * another in time. A departure missing is not refused.
     */
    val isValid: Boolean
        get() {
            val first = calls.firstOrNull() ?: return false
            if (first.station != from || fare < Money.ZERO || fare > TrainTripsEngine.MAXIMUM_FARE) return false
            if (boarded !in 0..LineAccountsEngine.MAXIMUM_HOURLY) return false
            var last = first.arrival
            for (call in calls) {
                if (call.arrival < last) return false
                last = call.arrival
                if (call.departure != null) {
                    if (call.departure < last) return false
                    last = call.departure
                }
            }
            if (arrival == null) return !isInterrupted
            return arrival >= calls.last().arrival && (isInterrupted || calls.last().station == to)
        }

    /** The planned times as `"plannedDeparture"` and `"plannedArrival"`; what is empty, false or nothing is left out. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "train" to MultiRegionJson.number(train),
        "line" to line?.let(MultiRegionJson::number),
        "from" to MultiRegionJson.number(from),
        "to" to MultiRegionJson.number(to),
        "plannedDeparture" to scheduledDeparture.toJson(),
        "plannedArrival" to scheduledArrival.toJson(),
        "deadhead" to if (isDeadhead) JsonValue.Bool(true) else null,
        "calls" to MultiRegionJson.array(calls),
        "arrival" to arrival?.toJson(),
        "interrupted" to if (isInterrupted) JsonValue.Bool(true) else null,
        "fare" to if (fare != Money.ZERO) fare.toJson() else null,
        "boarded" to if (boarded != 0L) MultiRegionJson.number(boarded) else null,
    )

    companion object {
        /**
         * Reads what [toJson] writes, refusing a record that is not valid;
         * [scale] is what an older save's amounts are multiplied by ([MoneyEngine]).
         */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): TrainTrip {
            val members = MultiRegionJsonObject(json)
            fun flag(key: String): Boolean = members.optional(key) != null && members.bool(key)
            fun time(key: String): GameTime = GameTime(members.long(key))
            val trip = TrainTrip(
                train = members.long("train"),
                line = members.optional("line")?.let(MultiRegionJson::asLong),
                from = members.long("from"),
                to = members.long("to"),
                scheduledDeparture = time("plannedDeparture"),
                scheduledArrival = time("plannedArrival"),
                isDeadhead = flag("deadhead"),
                calls = members.list("calls") { TripCall.fromJson(it) },
                arrival = members.optional("arrival")?.let { GameTime(MultiRegionJson.asLong(it)) },
                isInterrupted = flag("interrupted"),
                fare = MoneyEngine.ifPresent(members, "fare", scale),
                boarded = members.optional("boarded")?.let(MultiRegionJson::asLong) ?: 0,
            )
            if (!trip.isValid) throw MultiRegionDecodingException("A trip's calls and times must follow one another.")
            return trip
        }

        fun fromJson(text: String): TrainTrip = fromJson(MultiRegionJson.parse(text))
    }
}

/** The world's trip log: its trips by train and then by when they were sent out. */
internal data class TrainTripsLog(
    val trips: List<TrainTrip> = emptyList(),
    /** Whether the world keeps it: with the line accounts, which the screens that read it sit beside. */
    val isKept: Boolean = true,
)

/** The rules that write the trip log and check it. */
internal object TrainTripsEngine {
    /** The most a trip is credited, in cents: whole dollars within the most the accounts hold. */
    val MAXIMUM_FARE = Money(LineAccountsEngine.MAXIMUM_HOURLY / 100 * 100)

    /** What [problem] answers. */
    const val TRIP_PROBLEM = "Every trip in the log must be well formed, of a train ID handed out."
    const val ORDER_PROBLEM = "The trip log must be ordered by train and time, with only a train's last trip running."

    /** The trips of [train] in the log, in the order it ran them (`trips(of:)`). */
    fun trips(log: TrainTripsLog, train: Long): List<TrainTrip> = log.trips.filter { it.train == train }

    /**
     * [train], whose service has just come to wait at a stop, calls there at
     * [now] (`logArrival(of:)`): at the first stop of its timetable a new trip
     * opens, closing one still running as interrupted; at any other the running
     * trip gains the call; at the last it ends. [line] is the line that has it.
     */
    fun loggingArrival(log: TrainTripsLog, train: EmptyRunPlatTrain, line: Long?, now: GameTime): TrainTripsLog {
        val waiting = train.execution as? EmptyRunPlatExecution.WaitingAtStop
        if (!log.isKept || waiting == null) return log
        val call = TripCall(train.timetable[waiting.stop].station, now)
        val last = train.timetable.lastIndex
        val isLast = waiting.stop == last
        if (waiting.stop != 0) {
            // A trip from before the log was kept is not recorded halfway.
            val running = runningTripIndex(log.trips, train.id) ?: return log
            return log.replacing(running) { it.copy(calls = it.calls + call, arrival = if (isLast) now else it.arrival) }
        }
        val kept = droppingTrips(interruptingTrip(log, train.id, now), before = Math.subtractExact(day(now), 1L))
        val trip = TrainTrip(
            train = train.id,
            line = line,
            from = train.timetable[0].station,
            to = train.timetable[last].station,
            scheduledDeparture = shifted(train.timetable[0].departure, train, waiting.cycle),
            scheduledArrival = shifted(train.timetable[last].arrival, train, waiting.cycle),
            isDeadhead = train.isDeadheading,
            calls = listOf(call),
            arrival = if (isLast) now else null,
        )
        val slot = firstTripIndex(kept.trips, after = train.id)
        return kept.copy(trips = kept.trips.subList(0, slot) + trip + kept.trips.subList(slot, kept.trips.size))
    }

    /**
     * [train]'s running trip, if any, is due at its last call when the timetable
     * now has it, which came forward as the train turned back short
     * (`retimeRunningTrip(of:)`, decision 288).
     */
    fun retimingRunningTrip(log: TrainTripsLog, train: EmptyRunPlatTrain): TrainTripsLog {
        val waiting = train.execution as? EmptyRunPlatExecution.WaitingAtStop
        if (!log.isKept || waiting == null) return log
        val running = runningTripIndex(log.trips, train.id) ?: return log
        val due = shifted(train.timetable[train.timetable.lastIndex].arrival, train, waiting.cycle)
        return log.replacing(running) { it.copy(scheduledArrival = due) }
    }

    /**
     * [train] has left its call at [station] at [now]: its last trip's last call
     * there, if it has not left it yet, has its departure
     * (`logDeparture(of:from:)`).
     */
    fun loggingDeparture(log: TrainTripsLog, train: Long, station: Long, now: GameTime): TrainTripsLog {
        if (!log.isKept) return log
        val index = lastTripIndex(log.trips, train) ?: return log
        val trip = log.trips[index]
        val call = trip.calls[trip.calls.lastIndex]
        if (trip.isInterrupted || call.station != station || call.departure != null) return log
        return log.replacing(index) { it.copy(calls = it.calls.dropLast(1) + call.copy(departure = now)) }
    }

    /** [train]'s running trip, if any, ends at [now], interrupted (`interruptTrip(of:)`). */
    fun interruptingTrip(log: TrainTripsLog, train: Long, now: GameTime): TrainTripsLog {
        if (!log.isKept) return log
        val index = runningTripIndex(log.trips, train) ?: return log
        return log.replacing(index) { it.copy(arrival = now, isInterrupted = true) }
    }

    /**
     * [train]'s running trip took on [boarded] riders, and its line was given
     * [fare] of what they paid; both stop at the most the accounts hold
     * (`creditTrip(of:fare:boarded:)`).
     */
    fun creditingTrip(log: TrainTripsLog, train: Long, fare: Money, boarded: Long): TrainTripsLog {
        if (!log.isKept) return log
        val index = runningTripIndex(log.trips, train) ?: return log
        return log.replacing(index) {
            it.copy(
                fare = minOf(it.fare + fare, MAXIMUM_FARE),
                boarded = minOf(Math.addExact(it.boarded, boarded), LineAccountsEngine.MAXIMUM_HOURLY),
            )
        }
    }

    /**
     * Drops the finished trips sent out before day [before]
     * (`dropTrips(before:)`), whether or not the log is kept; a day too far off
     * to start in a game time drops all or nothing.
     */
    fun droppingTrips(log: TrainTripsLog, before: Long): TrainTripsLog {
        val start = before * GameTime.SECONDS_PER_DAY
        val fits = Math.multiplyHigh(before, GameTime.SECONDS_PER_DAY) == start shr 63
        val first = if (fits) start else if (before < 0) Long.MIN_VALUE else Long.MAX_VALUE
        return log.copy(trips = log.trips.filter { it.isRunning || it.sentOut.seconds >= first })
    }

    /**
     * What is wrong with the log, or `null` (`tripLogProblem(trainIDsBelow:)`):
     * each trip well formed and of a train ID handed out (1 up to [next]), ordered
     * by train and then by when they were sent out, and only a train's last trip
     * running.
     */
    fun problem(log: TrainTripsLog, next: Long): String? {
        if (!log.trips.all { it.isValid && it.train >= 1L && it.train < next }) return TRIP_PROBLEM
        val isOrdered = log.trips.zipWithNext().all { (earlier, later) ->
            earlier.train < later.train || earlier.train == later.train && earlier.sentOut <= later.sentOut && !earlier.isRunning
        }
        return if (isOrdered) null else ORDER_PROBLEM
    }

    /** The day [time] falls in (`dayIndex(of:)`). */
    private fun day(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    /** [time] of [train]'s timetable in [cycle] (`scheduledArrival(of:cycle:)` and `scheduledDeparture(of:cycle:)`). */
    private fun shifted(time: GameTime, train: EmptyRunPlatTrain, cycle: Long): GameTime {
        val period = train.timetablePeriod
        if (cycle <= 0 || period == null) return time
        return GameTime(Math.addExact(time.seconds, Math.multiplyExact(cycle, period)))
    }

    /** The index of [train]'s last trip, or `null`: the one before the first of a later train. */
    private fun lastTripIndex(trips: List<TrainTrip>, train: Long): Int? =
        (firstTripIndex(trips, after = train) - 1).takeIf { it >= 0 && trips[it].train == train }

    /** The index of the first trip of a train after [after], or the end, found by halving. */
    private fun firstTripIndex(trips: List<TrainTrip>, after: Long): Int {
        var low = 0
        var high = trips.size
        while (low < high) {
            val middle = (low + high) / 2
            if (trips[middle].train > after) high = middle else low = middle + 1
        }
        return low
    }

    /** The index of [train]'s running trip, or `null`. */
    private fun runningTripIndex(trips: List<TrainTrip>, train: Long): Int? =
        lastTripIndex(trips, train)?.takeIf { trips[it].isRunning }

    private fun TrainTripsLog.replacing(index: Int, change: (TrainTrip) -> TrainTrip): TrainTripsLog =
        copy(trips = trips.toMutableList().also { it[index] = change(it[index]) })
}
