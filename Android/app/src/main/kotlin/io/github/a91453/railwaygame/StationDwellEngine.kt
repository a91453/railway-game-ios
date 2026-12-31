package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of G1b, ARCHITECTURE decision 35): the reference
 * station-dwell arithmetic of `Sources/GameCore/Railway/StationDwell.swift`,
 * rule for rule.
 *
 * Times are in tenths of a second unless a function name specifies minutes.
 * Pure values, exact 64-bit integer arithmetic: where Swift traps on overflow
 * or precondition failure, this throws [ArithmeticException] or
 * [IllegalArgumentException]. GameCore stays the sole authority for a running
 * game. Change iOS first: the tests lock the Swift source.
 */

/** Door phase during a dwell (`StationDwell.DoorPhase`). */
internal enum class StationDwellDoorPhase(override val rawValue: String) : MultiRegionRawValue {
    OPENING("opening"),
    BOARDING("boarding"),
    CLOSING("closing"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): StationDwellDoorPhase? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** Result of [StationDwellEngine.coastCycle] (`StationDwell.coastCycle`). */
internal data class StationDwellCoastCycle(
    val cycle: Long,
    val dwell: Long,
    val travel: Long,
)

/** One call in a periodic timetable (`StationDwell.periodicTimetable`). */
internal data class StationDwellPeriodicCall(
    val station: Int,
    val arrival: Long,
    val departure: Long,
)

/** Periodic timetable result (`StationDwell.periodicTimetable`). */
internal data class StationDwellPeriodicTimetable(
    val calls: List<StationDwellPeriodicCall>,
    val period: Long,
)

/** Arrival and departure at one stop of a round-the-island loop (`StationDwell.loopTimetable`). */
internal data class StationDwellLoopCall(
    val arrival: Long,
    val departure: Long,
)

/** Pure dwell rules of `Sources/GameCore/Railway/StationDwell.swift` (`StationDwell`, decision 35). */
internal object StationDwellEngine {
    /** Minutes in a day (`GameTime.minutesPerDay`). */
    const val MINUTES_PER_DAY: Long = 24L * 60L

    /** Tenths of a second in a second (`StationDwell.tenthsPerSecond`). */
    const val TENTHS_PER_SECOND: Long = 10L

    // region Metro game dwells

    /** Metro dwell at an intermediate stop: 36 game seconds (`StationDwell.metroDwell`). */
    const val METRO_DWELL: Long = 360L

    /** Metro dwell at a terminal stop: 42 game seconds (`StationDwell.metroTerminalDwell`). */
    const val METRO_TERMINAL_DWELL: Long = 420L

    /** Metro door opening time: 8 s (`StationDwell.metroDoorOpening`). */
    const val METRO_DOOR_OPENING: Long = 80L

    /** Metro door closing lead before departure: 8.3 s (`StationDwell.metroDoorClosing`). */
    const val METRO_DOOR_CLOSING: Long = 83L

    /** High-speed door opening time: 7 s (`StationDwell.highSpeedDoorOpening`). */
    const val HIGH_SPEED_DOOR_OPENING: Long = 70L

    /** High-speed door closing lead before departure: 9 s (`StationDwell.highSpeedDoorClosing`). */
    const val HIGH_SPEED_DOOR_CLOSING: Long = 90L

    /** Reference boarding rate constant (`StationDwell.referenceBoardingRate`). */
    const val REFERENCE_BOARDING_RATE: Long = 2L

    /** Unused reference train dwell constant: 44 s (`StationDwell.referenceTrainDwellTime`). */
    const val REFERENCE_TRAIN_DWELL_TIME: Long = 440L

    /**
     * Dwell a metro train starts upon arriving at a stop
     * (`StationDwell.metroDwell(isServed:isRing:isTerminal:)`).
     */
    fun metroDwell(isServed: Boolean, isRing: Boolean, isTerminal: Boolean): Long {
        if (!isServed) return 0L
        return if (!isRing && isTerminal) METRO_TERMINAL_DWELL else METRO_DWELL
    }

    /**
     * Dwell left after a step of [after] (`StationDwell.remainingDwell(_:after:)`).
     */
    fun remainingDwell(remaining: Long, after: Long): Long =
        maxOf(0L, maxOf(0L, remaining) - maxOf(0L, after))

    /**
     * Metro line round-trip duration in tenths of a second, or `null` for
     * fewer than two stops (`StationDwell.metroRoundTrip(travel:stops:isRing:)`).
     */
    fun metroRoundTrip(travel: Long, stops: Int, isRing: Boolean): Long? {
        if (stops < 2) return null
        if (isRing) {
            return Math.addExact(travel, Math.multiplyExact(stops.toLong(), METRO_DWELL))
        }
        val runTwice = Math.multiplyExact(2L, travel)
        val midDwells = Math.multiplyExact(Math.multiplyExact(2L, (stops - 2).toLong()), METRO_DWELL)
        val termDwells = Math.multiplyExact(2L, METRO_TERMINAL_DWELL)
        return Math.addExact(Math.addExact(runTwice, midDwells), termDwells)
    }

    /**
     * Door phase with [remaining] left of a dwell of [total]
     * (`StationDwell.doorPhase(total:remaining:opening:closing:)`).
     */
    fun doorPhase(total: Long, remaining: Long, opening: Long, closing: Long): StationDwellDoorPhase {
        val clampedTotal = maxOf(TENTHS_PER_SECOND, total)
        val clampedRemaining = minOf(maxOf(0L, remaining), clampedTotal)
        if (clampedTotal - clampedRemaining < opening) return StationDwellDoorPhase.OPENING
        return if (clampedRemaining <= closing) StationDwellDoorPhase.CLOSING else StationDwellDoorPhase.BOARDING
    }

    /**
     * Metro door-close warning in game tenths at [speed]x real time
     * (`StationDwell.metroDoorCloseWarning(speed:)`).
     */
    fun metroDoorCloseWarning(speed: Long): Long =
        Math.multiplyExact(102L, maxOf(1L, speed))

    // endregion

    // region High-speed timetables

    /** Inserted high-speed stop dwell in minutes (`StationDwell.insertedStopMinutes`). */
    const val INSERTED_STOP_MINUTES: Long = 2L

    /**
     * High-speed stop dwell in minutes from arrival and departure minutes
     * (`StationDwell.stopMinutes(arrival:departure:)`).
     */
    fun stopMinutes(arrival: Long, departure: Long): Long {
        val gap = Math.subtractExact(departure, arrival) % MINUTES_PER_DAY
        return if (gap < 0L) gap + MINUTES_PER_DAY else gap
    }

    /**
     * Imported real-timetable stop dwell in minutes, matching truncating
     * remainder semantics (`StationDwell.importedStopMinutes(arrival:departure:isEndpoint:)`).
     */
    fun importedStopMinutes(arrival: Long, departure: Long, isEndpoint: Boolean): Long {
        if (isEndpoint) return 0L
        return maxOf(0L, Math.addExact(Math.subtractExact(departure, arrival), MINUTES_PER_DAY) % MINUTES_PER_DAY)
    }

    /**
     * Estimated stop dwell in minutes from listed leg duration and next
     * arrival; `null` outside `1..60` (`StationDwell.estimatedStopMinutes`).
     */
    fun estimatedStopMinutes(listedDuration: Long, departure: Long, nextArrival: Long): Long? {
        val run = Math.addExact(Math.subtractExact(nextArrival, departure), MINUTES_PER_DAY) % MINUTES_PER_DAY
        val dwell = Math.subtractExact(listedDuration, run)
        return if (dwell in 1L..60L) dwell else null
    }

    // endregion

    // region Live map dwells

    /** Default station dwell: 25 s (`StationDwell.defaultDwell`). */
    const val DEFAULT_DWELL: Long = 250L

    /** Least dwell of a coasting train: 15 s (`StationDwell.minimumCoastDwell`). */
    const val MINIMUM_COAST_DWELL: Long = 150L

    /** Observed dwell fallback when too few samples exist: 29 s (`StationDwell.observedDwellFallback`). */
    const val OBSERVED_DWELL_FALLBACK: Long = 290L

    /** Round-the-island loop departure time: 08:00 (`StationDwell.loopDeparture`). */
    const val LOOP_DEPARTURE: Long = 288_000L

    /** Round-the-island loop duration: 12 hours (`StationDwell.loopDuration`). */
    const val LOOP_DURATION: Long = 432_000L

    /** Round-the-island loop dwell per stop: 120 s (`StationDwell.loopDwell`). */
    const val LOOP_DWELL: Long = 1_200L

    /** High-speed departure middle-of-minute offset: 30 s (`StationDwell.highSpeedDepartureOffset`). */
    const val HIGH_SPEED_DEPARTURE_OFFSET: Long = 300L

    /**
     * Station dwell: own if positive, else line's if positive, else
     * [DEFAULT_DWELL] (`StationDwell.stationDwell(own:line:)`).
     */
    fun stationDwell(own: Long?, line: Long?): Long {
        if (own != null && own > 0L) return own
        if (line != null && line > 0L) return line
        return DEFAULT_DWELL
    }

    /**
     * Coasting train cycle split into `(cycle, dwell, travel)`
     * (`StationDwell.coastCycle(given:lastArrivalGap:run:)`).
     */
    fun coastCycle(given: Long?, lastArrivalGap: Long?, run: Long): StationDwellCoastCycle {
        val cycle = when {
            given != null && given > 0L -> given
            lastArrivalGap != null && lastArrivalGap > 0L -> lastArrivalGap
            else -> Math.addExact(run, DEFAULT_DWELL)
        }
        val dwell = minOf(maxOf(Math.subtractExact(cycle, run), MINIMUM_COAST_DWELL), cycle / 2L)
        return StationDwellCoastCycle(cycle = cycle, dwell = dwell, travel = Math.subtractExact(cycle, dwell))
    }

    /**
     * Periodic line timetable (`StationDwell.periodicTimetable(dwells:runs:isLoop:)`).
     *
     * Precondition: at least two stations and one run per gap.
     */
    fun periodicTimetable(
        dwells: List<Long?>,
        runs: List<Long>,
        isLoop: Boolean,
    ): StationDwellPeriodicTimetable {
        val count = dwells.size
        require(count >= 2 && runs.size == if (isLoop) count else count - 1) {
            "periodicTimetable requires at least two stations and one run per gap"
        }
        val sequence = if (isLoop) {
            (0 until count).toList() + 0
        } else {
            (0 until count).toList() + (0 until count - 1).reversed()
        }
        val calls = ArrayList<StationDwellPeriodicCall>(sequence.size)
        var time = 0L
        for ((index, station) in sequence.withIndex()) {
            if (index > 0) {
                val gap = if (isLoop || index <= count - 1) index - 1 else 2 * (count - 1) - index
                time = Math.addExact(time, runs[gap])
            }
            val rawDwell = dwells[station]
            val dwell = if (rawDwell != null && rawDwell > 0L) rawDwell else DEFAULT_DWELL
            val departure = Math.addExact(time, dwell)
            calls.add(StationDwellPeriodicCall(station = station, arrival = time, departure = departure))
            time = departure
        }
        return StationDwellPeriodicTimetable(calls = calls, period = time)
    }

    /**
     * Observed line dwell from countdown-board samples: upper median when at
     * least 8 samples and plausible (`StationDwell.observedLineDwell`).
     */
    fun observedLineDwell(samples: List<Long>, hasRunningTimes: Boolean, firstRun: Long): Long? {
        if (samples.size < 8) return null
        val median = samples.sorted()[samples.size / 2]
        val plausible = if (hasRunningTimes) {
            median > 0L && median < 1_800L
        } else {
            Math.addExact(firstRun, median) in 400L..2_400L
        }
        return if (plausible) median else null
    }

    /**
     * Round-the-island loop timetable (`StationDwell.loopTimetable(lengths:stops:)`).
     *
     * Precondition: one more stop than legs, at least one leg, and positive
     * total length.
     */
    fun loopTimetable(lengths: List<Long>, stops: List<Boolean>): List<StationDwellLoopCall> {
        var total = 0L
        for (length in lengths) total = Math.addExact(total, length)
        require(lengths.isNotEmpty() && stops.size == lengths.size + 1 && total > 0L) {
            "loopTimetable requires non-empty lengths, stops.size == lengths.size + 1, and total > 0"
        }
        val last = stops.size - 1
        var dwellingStops = 0L
        for (i in 1 until last) {
            if (stops[i]) dwellingStops += 1L
        }
        val travel = Math.subtractExact(
            LOOP_DURATION,
            Math.multiplyExact(Math.addExact(dwellingStops, 1L), LOOP_DWELL),
        )
        val times = ArrayList<StationDwellLoopCall>(stops.size)
        times.add(StationDwellLoopCall(arrival = LOOP_DEPARTURE, departure = LOOP_DEPARTURE + LOOP_DWELL))
        val travelSeconds = travel / TENTHS_PER_SECOND
        val twoTotal = Math.multiplyExact(2L, total)
        for (index in 1..last) {
            val numerator = Math.addExact(
                Math.multiplyExact(Math.multiplyExact(2L, lengths[index - 1]), travelSeconds),
                total,
            )
            val seconds = numerator / twoTotal
            val arrival = Math.addExact(times[index - 1].departure, Math.multiplyExact(seconds, TENTHS_PER_SECOND))
            val departure = if (index < last && stops[index]) Math.addExact(arrival, LOOP_DWELL) else arrival
            times.add(StationDwellLoopCall(arrival = arrival, departure = departure))
        }
        times[last] = StationDwellLoopCall(
            arrival = LOOP_DEPARTURE + LOOP_DURATION,
            departure = LOOP_DEPARTURE + LOOP_DURATION,
        )
        return times
    }

    // endregion
}
