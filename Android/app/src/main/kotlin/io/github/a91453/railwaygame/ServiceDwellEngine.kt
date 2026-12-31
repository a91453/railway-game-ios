package io.github.a91453.railwaygame

/*
 * Decision 2150 (Android port of decision 39, Stage W2b): the service dwell,
 * service times and lateness rules of
 * `Sources/GameCore/Railway/ServiceDwell.swift`, rule for rule, over plain
 * values.
 *
 * Covers dwell constants (36 s intermediate / 42 s terminal, 8 s door open,
 * 9 s door close, 2 pax/door/s × 4 doors/car), `ServiceTimes` JSON encoding
 * and structural validation (`fits`, `latest(throwing:)`), and live
 * `lateness(of:)` calculation with overflow-safe `gap(from:to:)`.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift source.
 */

/**
 * The run of a service's train from the call it left to the next (`ServiceRun`,
 * Stage W2c), as nested inside [ServiceDwellTimes].
 */
internal data class ServiceDwellRun(
    val start: GameTime,
    val length: Long,
    val seconds: Long,
    val limits: List<TrackSpeedLimit> = emptyList(),
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "start" to MultiRegionJson.number(start.seconds),
        "length" to MultiRegionJson.number(length),
        "seconds" to MultiRegionJson.number(seconds),
        "limits" to if (limits.isNotEmpty()) MultiRegionJson.array(limits) else null,
    )

    companion object {
        fun fromJson(json: JsonValue): ServiceDwellRun {
            val members = MultiRegionJsonObject(json)
            val start = GameTime(members.long("start"))
            val length = members.long("length")
            val seconds = members.long("seconds")
            if (length < 1L) {
                throw MultiRegionDecodingException("A run's length must be at least 1.")
            }
            if (seconds !in 1L..ServiceDwellEngine.MAXIMUM_RUN_SECONDS) {
                throw MultiRegionDecodingException(
                    "A run takes 1 to ${ServiceDwellEngine.MAXIMUM_RUN_SECONDS} seconds.",
                )
            }
            val limits = if ("limits" in members.keys) {
                members.list("limits", TrackSpeedLimit::fromJson)
            } else {
                emptyList()
            }
            if (!limits.all { it.start in 0L..<it.end && it.end <= length && it.speed >= 1L }) {
                throw MultiRegionDecodingException(
                    "A run's speed limits must lie within it, each over some way, at 1 km/h or more.",
                )
            }
            return ServiceDwellRun(start = start, length = length, seconds = seconds, limits = limits)
        }
    }
}

/** Active timetable service execution phase (`TimetableExecution`). */
internal sealed interface ServiceDwellExecution : MultiRegionEncodable {
    val stop: Int
    val cycle: Long

    data class WaitingAtStop(override val stop: Int, override val cycle: Long = 0L) : ServiceDwellExecution
    data class TravellingToStop(override val stop: Int, override val cycle: Long = 0L) : ServiceDwellExecution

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
        fun fromJson(json: JsonValue): ServiceDwellExecution {
            val members = MultiRegionJsonObject(json)
            val phase = members.text("phase")
            val stop = members.int("stop")
            val cycle = if ("cycle" in members.keys) members.long("cycle") else 0L
            if (stop < 0) throw MultiRegionDecodingException("A timetable index cannot be negative.")
            if (cycle < 0L) throw MultiRegionDecodingException("A timetable cycle cannot be negative.")
            return when (phase) {
                "waiting" -> WaitingAtStop(stop = stop, cycle = cycle)
                "travelling" -> TravellingToStop(stop = stop, cycle = cycle)
                else -> throw MultiRegionDecodingException("Unknown service phase \"$phase\".")
            }
        }
    }
}

/**
 * Actual arrival, dwell progress, departure and running curve of a train's
 * active service (`ServiceTimes`, Stage W2b).
 *
 * Saved as `{"arrival": s}` plus `"exchangeEnd"`, `"closing"`, `"departure"`,
 * `"run"` only when set; explicit `null` is rejected.
 */
internal data class ServiceDwellTimes(
    val arrival: GameTime,
    val exchangeEnd: GameTime? = null,
    val closing: GameTime? = null,
    val departure: GameTime? = null,
    val run: ServiceDwellRun? = null,
) : MultiRegionEncodable {
    /** Whether these times structurally fit [execution] without checking the clock (`ServiceTimes.fits(_:)`). */
    fun fits(execution: ServiceDwellExecution): Boolean = when (execution) {
        is ServiceDwellExecution.WaitingAtStop -> {
            if (departure != null && departure > arrival) {
                false
            } else if (run != null) {
                false
            } else if (exchangeEnd == null) {
                closing == null
            } else {
                val opened = arrival.seconds + ServiceDwellEngine.DOOR_OPENING
                val overflow = ((arrival.seconds xor opened) and (ServiceDwellEngine.DOOR_OPENING xor opened)) < 0L
                if (overflow || exchangeEnd.seconds < opened) {
                    false
                } else {
                    closing?.let { it >= exchangeEnd } ?: true
                }
            }
        }

        is ServiceDwellExecution.TravellingToStop -> {
            if (departure == null || exchangeEnd != null || closing != null) {
                false
            } else {
                departure >= arrival && (run?.let { it.start >= departure } ?: true)
            }
        }
    }

    /** Latest stored timestamp the clock cannot be before (`ServiceTimes.latest`). */
    val latest: GameTime
        get() = latest(throwing = 0L)

    /** Latest stored timestamp, counting a run's start [throwing] seconds earlier (`ServiceTimes.latest(throwing:)`). */
    fun latest(throwing: Long): GameTime {
        val runStart = run?.let { r ->
            val earlier = r.start.seconds - throwing
            val overflow = ((r.start.seconds xor throwing) and (r.start.seconds xor earlier)) < 0L
            if (overflow) r.start else GameTime(earlier)
        }
        return listOfNotNull(arrival, closing, departure, runStart).max()
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "arrival" to MultiRegionJson.number(arrival.seconds),
        "exchangeEnd" to exchangeEnd?.let { MultiRegionJson.number(it.seconds) },
        "closing" to closing?.let { MultiRegionJson.number(it.seconds) },
        "departure" to departure?.let { MultiRegionJson.number(it.seconds) },
        "run" to run?.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue): ServiceDwellTimes {
            val members = MultiRegionJsonObject(json)
            val arrival = GameTime(members.long("arrival"))
            val exchangeEnd = if ("exchangeEnd" in members.keys) GameTime(members.long("exchangeEnd")) else null
            val closing = if ("closing" in members.keys) GameTime(members.long("closing")) else null
            val departure = if ("departure" in members.keys) GameTime(members.long("departure")) else null
            val run = if ("run" in members.keys) ServiceDwellRun.fromJson(members.value("run")) else null
            return ServiceDwellTimes(
                arrival = arrival,
                exchangeEnd = exchangeEnd,
                closing = closing,
                departure = departure,
                run = run,
            )
        }
    }
}

/** One entry of a train's timetable (`ScheduledStop`, as read by lateness). */
internal data class ServiceDwellStop(
    val station: Long,
    val arrival: GameTime,
    val departure: GameTime,
)

/** Index and cycle of a timetable call. */
internal data class ServiceDwellCall(
    val stop: Int,
    val cycle: Long,
)

/** A train snapshot as read by [ServiceDwellEngine.lateness]. */
internal data class ServiceDwellTrain(
    val id: Long,
    val timetable: List<ServiceDwellStop> = emptyList(),
    val timetablePeriod: Long? = null,
    val execution: ServiceDwellExecution? = null,
    val times: ServiceDwellTimes? = null,
) {
    /** Scheduled departure at [stop] in [cycle] (`Train.scheduledDeparture(of:cycle:)`). */
    fun scheduledDeparture(stop: Int, cycle: Long): GameTime {
        val departure = timetable[stop].departure
        if (cycle <= 0L || timetablePeriod == null) return departure
        return GameTime(Math.addExact(departure.seconds, Math.multiplyExact(cycle, timetablePeriod)))
    }

    /** Scheduled arrival at [stop] in [cycle] (`Train.scheduledArrival(of:cycle:)`). */
    fun scheduledArrival(stop: Int, cycle: Long): GameTime {
        val arrival = timetable[stop].arrival
        if (cycle <= 0L || timetablePeriod == null) return arrival
        return GameTime(Math.addExact(arrival.seconds, Math.multiplyExact(cycle, timetablePeriod)))
    }

    /** Call immediately preceding ([stop], [cycle]), or `null` for (0, 0) (`Train.call(before:cycle:)`). */
    fun callBefore(stop: Int, cycle: Long): ServiceDwellCall? {
        if (stop > 0) return ServiceDwellCall(stop - 1, cycle)
        return if (cycle > 0L) ServiceDwellCall(timetable.size - 1, cycle - 1L) else null
    }
}

/** World snapshot as read by [ServiceDwellEngine.lateness]. */
internal data class ServiceDwellWorld(
    val now: GameTime,
    val trains: List<ServiceDwellTrain>,
)

/** The service dwell and lateness rules of decision 39 (`ServiceDwell`). */
internal object ServiceDwellEngine {
    /** Tenths of a second in one second (`StationDwell.tenthsPerSecond`). */
    const val TENTHS_PER_SECOND: Long = 10L

    /** Intermediate stop dwell in tenths of a second (`StationDwell.metroDwell`). */
    const val METRO_DWELL_TENTHS: Long = 360L

    /** Terminal stop dwell in tenths of a second (`StationDwell.metroTerminalDwell`). */
    const val METRO_TERMINAL_DWELL_TENTHS: Long = 420L

    /** Door opening time in tenths of a second (`StationDwell.metroDoorOpening`). */
    const val METRO_DOOR_OPENING_TENTHS: Long = 80L

    /** Door closing time in tenths of a second (`StationDwell.metroDoorClosing`). */
    const val METRO_DOOR_CLOSING_TENTHS: Long = 83L

    /** Reference boarding rate per door per second (`StationDwell.referenceBoardingRate`). */
    const val REFERENCE_BOARDING_RATE: Long = 2L

    /** Longest run duration accepted by `ServiceRun` (`RunningCurve.maximumSeconds`). */
    const val MAXIMUM_RUN_SECONDS: Long = (1L shl 32) / 1_000L

    /** Minimum dwell at an intermediate call, in seconds (`ServiceDwell.minimum`). */
    const val MINIMUM: Long = METRO_DWELL_TENTHS / TENTHS_PER_SECOND

    /** Minimum dwell at a terminal or turnback call, in seconds (`ServiceDwell.terminalMinimum`). */
    const val TERMINAL_MINIMUM: Long = METRO_TERMINAL_DWELL_TENTHS / TENTHS_PER_SECOND

    /** Whole seconds doors take to open (`ServiceDwell.doorOpening`). */
    const val DOOR_OPENING: Long = METRO_DOOR_OPENING_TENTHS / TENTHS_PER_SECOND

    /** Whole seconds doors take to close, 8.3 s rounded up (`ServiceDwell.doorClosing`). */
    const val DOOR_CLOSING: Long = (METRO_DOOR_CLOSING_TENTHS + TENTHS_PER_SECOND - 1L) / TENTHS_PER_SECOND

    /** Passengers through one door per second (`ServiceDwell.passengersPerDoorPerSecond`). */
    const val PASSENGERS_PER_DOOR_PER_SECOND: Long = REFERENCE_BOARDING_RATE

    /** Platform-side doors per car (`ServiceDwell.doorsPerCar`). */
    const val DOORS_PER_CAR: Long = 4L

    /** Minimum dwell at a call, including door times (`ServiceDwell.minimumDwell(isTerminal:)`). */
    fun minimumDwell(isTerminal: Boolean): Long = if (isTerminal) TERMINAL_MINIMUM else MINIMUM

    /** Passengers per second through all doors of a [cars]-car train (`ServiceDwell.passengersPerSecond(cars:)`). */
    fun passengersPerSecond(cars: Int): Long =
        Math.multiplyExact(PASSENGERS_PER_DOOR_PER_SECOND * DOORS_PER_CAR, cars.toLong())

    /**
     * Whole seconds [count] passengers take to alight or board a [cars]-car
     * train, rounded up (`ServiceDwell.exchangeSeconds(_:cars:)`).
     */
    fun exchangeSeconds(count: Long, cars: Int): Long {
        require(count >= 0L && cars >= 1) { "exchangeSeconds requires count >= 0 and cars >= 1" }
        val rate = passengersPerSecond(cars)
        return count / rate + if (count % rate == 0L) 0L else 1L
    }

    /**
     * How late train [trainId]'s active service is at [world.now], in whole
     * seconds; negative when early, `null` when unknown or inactive
     * (`GameWorld.lateness(of:)`).
     */
    fun lateness(world: ServiceDwellWorld, trainId: Long): Long? {
        val train = world.trains.firstOrNull { it.id == trainId } ?: return null
        val execution = train.execution ?: return null
        val times = train.times ?: return null
        val now = world.now
        return when (execution) {
            is ServiceDwellExecution.WaitingAtStop -> {
                val departure = train.scheduledDeparture(execution.stop, execution.cycle)
                if (now > departure) return gap(departure, now)
                val arrival = train.scheduledArrival(execution.stop, execution.cycle)
                if (times.arrival < arrival) -gap(times.arrival, arrival) else 0L
            }

            is ServiceDwellExecution.TravellingToStop -> {
                var late = 0L
                val left = times.departure
                val previous = train.callBefore(execution.stop, execution.cycle)
                if (left != null && previous != null) {
                    late = maxOf(late, gap(train.scheduledDeparture(previous.stop, previous.cycle), left))
                }
                val arrival = train.scheduledArrival(execution.stop, execution.cycle)
                if (now > arrival) {
                    late = maxOf(late, gap(arrival, now))
                }
                late
            }
        }
    }

    /** `to − from` in seconds, clamped to `Long.MIN_VALUE + 1 .. Long.MAX_VALUE` (`GameWorld.gap(from:to:)`). */
    fun gap(from: GameTime, to: GameTime): Long {
        val diff = to.seconds - from.seconds
        val overflow = ((to.seconds xor from.seconds) and (to.seconds xor diff)) < 0L
        return if (overflow) {
            if (to > from) Long.MAX_VALUE else Long.MIN_VALUE + 1L
        } else {
            diff
        }
    }
}
