package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of Phase 4.5 Stages S2 / S3 / F3c, Phase 4.6
 * Stage T / W2b / W2c, decisions 32, 51, 58, 172, 209, 217, 227, 961, 970,
 * 1138 and 1805): train identity, train value record, timetable scheduling
 * queries, type-change side effects (`fareClass` / `loadLimit`), and strict
 * save JSON encoding / decoding of `Sources/GameCore/Railway/Train.swift`,
 * rule for rule.
 *
 * Reuses `StationID`, `TrackEdgeID`, `TrackEdgeDirection`, `TrackTraversal`,
 * `TrackResource`, `ScheduledStop`, `ServiceDwellExecution`,
 * `ServiceDwellTimes`, `ServiceDwellRun`, `HeadwayOvTrafficVisit`,
 * `TrainLengthEngine`, `TrainPerformance`, `TrainType`, `TrainTypeEngine`,
 * `TrainTraction`, `TrainGauge`, `RollingStockTrackSystem`, `GameTime`,
 * `InterlockingTraversal`, `InterlockingDirection` and `MultiRegionJson`.
 * Pure values, exact 64-bit integers; GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** Stable identifier of a train, unique within a `GameWorld` (`TrainID`). */
@JvmInline
internal value class TrainID(val rawValue: Long) : Comparable<TrainID>, MultiRegionEncodable {
    override fun compareTo(other: TrainID): Int = rawValue.compareTo(other.rawValue)

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue)

    companion object {
        fun of(rawValue: Int): TrainID = TrainID(rawValue.toLong())

        fun fromJson(json: JsonValue): TrainID = TrainID(MultiRegionJson.asLong(json))

        fun fromJson(text: String): TrainID = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * Where a placed train stands on the track network (`TrainPosition.onEdge`),
 * mirroring Swift's wire format and validation rules without colliding with
 * standalone `TrainPosition`.
 */
internal data class TrainCorePosition(
    val traversal: TrackTraversal,
    val offset: Long,
) : MultiRegionEncodable {
    val isWellFormed: Boolean get() = traversal.edge.number >= 1L && offset >= 0L

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "onEdge" to MultiRegionJson.obj(
            "edge" to MultiRegionJson.number(traversal.edge.number),
            "direction" to traversal.direction.toJson(),
            "offset" to MultiRegionJson.number(offset),
        ),
    )

    companion object {
        private val POSITION_KEYS = setOf("atNode", "onLink", "onEdge")

        fun fromJson(json: JsonValue): TrainCorePosition {
            val container = MultiRegionJsonObject(json)
            val known = container.keys.filter { it in POSITION_KEYS }
            if (known.size != 1) {
                throw MultiRegionDecodingException("A train position needs exactly one key, \"onEdge\".")
            }
            return when (val kind = known[0]) {
                "atNode", "onLink" -> throw MultiRegionDecodingException(
                    "A train on the grid (\"$kind\") is no longer supported: " +
                        "the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )

                else -> {
                    val edgeObj = MultiRegionJsonObject(container.value("onEdge"))
                    val edge = edgeObj.long("edge")
                    val direction = TrackEdgeDirection.fromJson(edgeObj.value("direction"))
                    val offset = edgeObj.long("offset")
                    val position = TrainCorePosition(
                        traversal = TrackTraversal(edge = TrackEdgeID.edge(edge), direction = direction),
                        offset = offset,
                    )
                    if (!position.isWellFormed) {
                        throw MultiRegionDecodingException(
                            "A position on the track network needs an edge from 1 and an offset of 0 or more.",
                        )
                    }
                    position
                }
            }
        }

        fun fromJson(text: String): TrainCorePosition = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * A train's rate and explicit path ahead (`TrainMovement`), mirroring Swift's
 * wire format and structural checks without colliding with standalone
 * `TrainMovement`.
 */
internal data class TrainCoreMovement(
    val rate: Long = 0L,
    val cursor: Int = 0,
    val edges: List<TrackEdgeID> = emptyList(),
    val end: Long? = null,
) : MultiRegionEncodable {
    val remainingEdges: List<TrackEdgeID>
        get() = if (edges.isEmpty()) emptyList() else edges.subList(cursor, edges.size)

    val isWellFormed: Boolean
        get() {
            if (rate < 0L) return false
            if (end != null && end < if (edges.isEmpty()) 0L else 1L) return false
            if (if (edges.isEmpty()) cursor != 0 else cursor !in edges.indices) return false
            if (edges.any { it.number < 1L }) return false
            return (1 until edges.size).none { edges[it] == edges[it - 1] }
        }

    fun fits(position: TrainCorePosition?): Boolean {
        if (position == null) return this == IDLE
        if (edges.isEmpty()) return end == null || position.offset <= end
        if (cursor >= 1 && edges[cursor - 1] != position.traversal.edge) return false
        return edges[cursor] != position.traversal.edge
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "rate" to MultiRegionJson.number(rate),
        "cursor" to MultiRegionJson.number(cursor.toLong()),
        "edges" to if (edges.isEmpty()) null else MultiRegionJson.numbers(edges.map { it.number }),
        "end" to end?.let(MultiRegionJson::number),
    )

    companion object {
        val IDLE = TrainCoreMovement()

        fun fromJson(json: JsonValue): TrainCoreMovement {
            val members = MultiRegionJsonObject(json)
            if ("continuation" in members.keys && MultiRegionJson.list(members.value("continuation")) { it }.isNotEmpty()) {
                throw MultiRegionDecodingException(
                    "A path on the grid (\"continuation\") is no longer supported: " +
                        "the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )
            }
            val movement = TrainCoreMovement(
                rate = members.long("rate"),
                cursor = members.int("cursor"),
                edges = if ("edges" in members.keys) {
                    members.longs("edges").map(TrackEdgeID::edge)
                } else {
                    emptyList()
                },
                end = if ("end" in members.keys) members.long("end") else null,
            )
            if (!movement.isWellFormed) {
                throw MultiRegionDecodingException(
                    "A train movement needs a non-negative rate, a cursor inside its edges unless they are spent, " +
                        "edges from 1 without an edge straight after itself, and an end that is not negative, " +
                        "and above 0 while edges are left.",
                )
            }
            return movement
        }

        fun fromJson(text: String): TrainCoreMovement = fromJson(MultiRegionJson.parse(text))
    }
}

/** A stop index and repeating cycle (`Train.call(before:cycle:)` / `Train.call(after:cycle:)`). */
internal data class TrainCall(
    val stop: Int,
    val cycle: Long,
)

/**
 * A train owned by the player (`Train`, `Sources/GameCore/Railway/Train.swift`,
 * plus its extensions from `TrainType.swift` and `TrackGauge.swift`).
 */
internal data class Train(
    val id: TrainID,
    val name: String,
    val position: TrainCorePosition? = null,
    val movement: TrainCoreMovement = TrainCoreMovement.IDLE,
    val timetable: List<ScheduledStop> = emptyList(),
    val timetablePeriod: Long? = null,
    val execution: ServiceDwellExecution? = null,
    val trafficVisits: List<HeadwayOvTrafficVisit> = emptyList(),
    val times: ServiceDwellTimes? = null,
    val cars: Int = TrainLengthEngine.MINIMUM_CARS,
    val type: TrainType? = null,
    val carPitch: Long = TrainLengthEngine.CAR_LENGTH,
    val fareClass: Long = TrainTypeEngine.STANDARD_FARE_CLASS,
    val loadLimit: Long = TrainTypeEngine.legacyLoadLimit(of = null),
    val trailEdges: List<TrackEdgeID> = emptyList(),
    val reservation: List<TrackResource> = emptyList(),
    val performance: TrainPerformance = TrainPerformance.STANDARD,
    val isDeadheading: Boolean = false,
    val isStandingAside: Boolean = false,
) : MultiRegionEncodable {
    /**
     * Returns a copy with [newType], mirroring Swift `Train.type.didSet`
     * (decision 1138): changing to a different type adopts that type's
     * [fareClass] and [loadLimit]; setting the same type keeps both as they are.
     */
    fun withType(newType: TrainType?): Train {
        if (newType == type) return this
        return copy(
            type = newType,
            fareClass = TrainTypeEngine.fareClass(of = newType),
            loadLimit = TrainTypeEngine.loadLimit(of = newType),
        )
    }

    /** Body length from first car centre to last car centre (`Train.length`). */
    val length: Long get() = TrainLengthEngine.length(cars, carPitch)

    /** Wheels and body of this train (`Train.gauge`, decision 970). */
    val gauge: TrainGauge? get() = type?.gauge

    /** Track system this train runs on (`Train.trackSystem`, decision 951). */
    val trackSystem: RollingStockTrackSystem get() = type?.trackSystem ?: RollingStockTrackSystem.CONVENTIONAL

    /** What moves this train (`Train.traction`, decision 1805). */
    val traction: TrainTraction get() = TrainTypeEngine.traction(of = type)

    /** Rated passenger capacity per car (`Train.ratedCapacityPerCar`). */
    val ratedCapacityPerCar: Long get() = TrainTypeEngine.ratedCapacityPerCar(of = type)

    /** Doors on each car's platform side (`Train.doorsPerCar`). */
    val doorsPerCar: Long get() = TrainTypeEngine.doorsPerCar(of = type)

    /** Total rated capacity (`Train.ratedCapacity`). */
    val ratedCapacity: Long get() = Math.multiplyExact(cars.toLong(), ratedCapacityPerCar)

    /** Maximum passenger capacity (`Train.capacity`, decision 1138). */
    val capacity: Long get() = TrainTypeEngine.capacity(rated = ratedCapacity, loadLimit = loadLimit)

    /** Whether this train may run on mountain track (`Train.climbsMountains`). */
    val climbsMountains: Boolean get() = type?.climbsMountains ?: false

    /** Type's own factory performance, or `null` (`Train.factoryPerformance`, decision 961). */
    val factoryPerformance: TrainPerformance? get() = type?.performance

    /** Whether running with a performance other than its type's (`Train.hasCustomPerformance`). */
    val hasCustomPerformance: Boolean get() = factoryPerformance?.let { it != performance } ?: false

    /** Passenger exchange rate per second across all doors (`Train.passengersPerSecond`). */
    val passengersPerSecond: Long get() = TrainTypeEngine.passengersPerSecond(of = type, cars = cars)

    /** Whole seconds for [count] passengers to board or alight in [crowd] thousandths (`Train.exchangeSeconds`). */
    fun exchangeSeconds(count: Long, crowd: Long = 0L): Long =
        TrainTypeEngine.exchangeSeconds(count = count, of = type, cars = cars, crowd = crowd)

    /** Scheduled departure from [stop] in [cycle] (`Train.scheduledDeparture(of:cycle:)`). */
    fun scheduledDeparture(stop: Int, cycle: Long): GameTime {
        val departure = timetable[stop].departure
        val period = timetablePeriod
        if (cycle <= 0L || period == null) return departure
        return GameTime(Math.addExact(departure.seconds, Math.multiplyExact(cycle, period)))
    }

    /** Scheduled arrival at [stop] in [cycle] (`Train.scheduledArrival(of:cycle:)`). */
    fun scheduledArrival(stop: Int, cycle: Long): GameTime {
        val arrival = timetable[stop].arrival
        val period = timetablePeriod
        if (cycle <= 0L || period == null) return arrival
        return GameTime(Math.addExact(arrival.seconds, Math.multiplyExact(cycle, period)))
    }

    /** Call before ([stop], [cycle]), or `null` at `(0, 0)` (`Train.call(before:cycle:)`). */
    fun callBefore(stop: Int, cycle: Long): TrainCall? {
        if (stop > 0) return TrainCall(stop = stop - 1, cycle = cycle)
        return if (cycle > 0L) TrainCall(stop = timetable.size - 1, cycle = cycle - 1L) else null
    }

    /** Call after ([stop], [cycle]), or `null` when complete (`Train.call(after:cycle:)`). */
    fun callAfter(stop: Int, cycle: Long): TrainCall? {
        if (stop + 1 < timetable.size) return TrainCall(stop = stop + 1, cycle = cycle)
        val period = timetablePeriod ?: return null
        if (cycle >= ScheduledStop.lastCycle(timetable, period)) return null
        return TrainCall(stop = 0, cycle = cycle + 1L)
    }

    /** First cycle started at [now] (`Train.startingCycle(at:)`). */
    fun startingCycle(at: GameTime): Long {
        val period = timetablePeriod ?: return 0L
        val departure = timetable[0].departure.seconds
        if (at.seconds <= departure) return 0L
        val late = Math.subtractExact(at.seconds, departure)
        val cycles = late / period + if (late % period == 0L) 0L else 1L
        return minOf(cycles, ScheduledStop.lastCycle(timetable, period))
    }

    /** Encodes in exact iOS `Train.encode(to:)` canonical form, omitting default values. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to id.toJson(),
        "name" to MultiRegionJson.text(name),
        "position" to position?.toJson(),
        "movement" to if (movement != TrainCoreMovement.IDLE) movement.toJson() else null,
        "timetable" to if (timetable.isNotEmpty()) MultiRegionJson.array(timetable) else null,
        "period" to timetablePeriod?.let(MultiRegionJson::number),
        "execution" to execution?.toJson(),
        "times" to times?.toJson(),
        "trafficVisits" to if (trafficVisits.isNotEmpty()) MultiRegionJson.array(trafficVisits) else null,
        "cars" to if (cars != TrainLengthEngine.MINIMUM_CARS) MultiRegionJson.number(cars.toLong()) else null,
        "type" to type?.toJson(),
        "carPitch" to if (carPitch != TrainLengthEngine.CAR_LENGTH) MultiRegionJson.number(carPitch) else null,
        "fareClass" to if (fareClass != TrainTypeEngine.STANDARD_FARE_CLASS) MultiRegionJson.number(fareClass) else null,
        "loadLimit" to if (loadLimit != TrainTypeEngine.legacyLoadLimit(of = type)) {
            MultiRegionJson.number(loadLimit)
        } else {
            null
        },
        "trailEdges" to if (trailEdges.isNotEmpty()) MultiRegionJson.numbers(trailEdges.map { it.number }) else null,
        "reservation" to if (reservation.isNotEmpty()) MultiRegionJson.array(reservation) else null,
        "performance" to if (performance != TrainPerformance.STANDARD) performance.toJson() else null,
        "deadhead" to if (isDeadheading) JsonValue.Bool(true) else null,
        "standingAside" to if (isStandingAside) JsonValue.Bool(true) else null,
    )

    companion object {
        /**
         * Decodes a train matching `Train.init(from:)` rule for rule.
         *
         * [canBuildRunCurve] validates the `run.curve(for: performance) != nil`
         * invariant when a `ServiceDwellRun` is present; callers with a curve
         * solver can pass it directly.
         */
        fun fromJson(
            json: JsonValue,
            canBuildRunCurve: (ServiceDwellRun, TrainPerformance) -> Boolean = { _, _ -> true },
        ): Train {
            val container = MultiRegionJsonObject(json)
            val id = TrainID.fromJson(container.value("id"))
            val name = container.text("name")
            val position = if ("position" in container.keys) {
                TrainCorePosition.fromJson(container.value("position"))
            } else {
                null
            }
            val movement = if ("movement" in container.keys) {
                TrainCoreMovement.fromJson(container.value("movement"))
            } else {
                TrainCoreMovement.IDLE
            }
            val timetable = if ("timetable" in container.keys) {
                container.list("timetable", ScheduledStop::fromJson)
            } else {
                emptyList()
            }
            val timetablePeriod = if ("period" in container.keys) container.long("period") else null
            val execution = if ("execution" in container.keys) {
                ServiceDwellExecution.fromJson(container.value("execution"))
            } else {
                null
            }
            val trafficVisits = if ("trafficVisits" in container.keys) {
                container.list("trafficVisits", HeadwayOvTrafficVisit::fromJson)
            } else {
                emptyList()
            }
            val times = if ("times" in container.keys) {
                ServiceDwellTimes.fromJson(container.value("times"))
            } else {
                null
            }
            val cars = if ("cars" in container.keys) container.int("cars") else TrainLengthEngine.MINIMUM_CARS
            val type = if ("type" in container.keys) TrainType.fromJson(container.value("type")) else null

            val carPitch = container.optional("carPitch")?.let(MultiRegionJson::asLong) ?: TrainLengthEngine.CAR_LENGTH
            if (!TrainLengthEngine.isCarPitch(carPitch)) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue}'s cars are $carPitch apart, which is no car's length.",
                )
            }
            val fareClass = container.optional("fareClass")?.let(MultiRegionJson::asLong)
                ?: TrainTypeEngine.STANDARD_FARE_CLASS
            val loadLimit = container.optional("loadLimit")?.let(MultiRegionJson::asLong)
                ?: TrainTypeEngine.legacyLoadLimit(of = type)
            if (fareClass !in TrainTypeEngine.FARE_CLASSES || loadLimit !in TrainTypeEngine.LOAD_LIMITS) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue}'s fare class $fareClass or load limit $loadLimit is out of range.",
                )
            }
            if ("trail" in container.keys) {
                val gridTrail = container.list("trail") { cell ->
                    val cellObj = MultiRegionJsonObject(cell)
                    cellObj.int("x")
                    cellObj.int("y")
                    cell
                }
                if (gridTrail.isNotEmpty()) {
                    throw MultiRegionDecodingException(
                        "Train ${id.rawValue} has a body on the grid, which is no longer supported: " +
                            "the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                    )
                }
            }
            val trailEdges = if ("trailEdges" in container.keys) {
                container.longs("trailEdges").map(TrackEdgeID::edge)
            } else {
                emptyList()
            }
            val reservation = if ("reservation" in container.keys) {
                container.list("reservation", TrackResource::fromJson)
            } else {
                emptyList()
            }
            val performance = if ("performance" in container.keys) {
                TrainPerformance.fromJson(container.value("performance"))
            } else {
                TrainPerformance.STANDARD
            }
            val isDeadheading = if ("deadhead" in container.keys) container.bool("deadhead") else false
            if (isDeadheading && (execution == null || timetable.size != 2)) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue} is marked as running empty to a line's end without a service of two stops.",
                )
            }
            val isStandingAside = container.optional("standingAside")?.let(::asBool) ?: false
            if ("standingAside" in container.keys && (!isStandingAside || execution != null)) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue} is written as standing aside with a service, or with false.",
                )
            }
            val reservationOrdered = (0 until maxOf(0, reservation.size - 1)).all { i ->
                reservation[i] < reservation[i + 1]
            }
            if (!reservationOrdered || (position == null && reservation.isNotEmpty())) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue}'s reservation must be in resource order without repeats, " +
                        "and only on a placed train.",
                )
            }
            if (cars !in TrainLengthEngine.MINIMUM_CARS..TrainLengthEngine.MAXIMUM_CARS) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue} has $cars cars; a train has " +
                        "${TrainLengthEngine.MINIMUM_CARS} to ${TrainLengthEngine.MAXIMUM_CARS}.",
                )
            }
            val length = TrainLengthEngine.length(cars, carPitch)
            if (position != null) {
                if (length != 0L && position.offset <= 0L) {
                    throw MultiRegionDecodingException("Train ${id.rawValue} has a body at offset 0.")
                }
                if (trailEdges.any { it.number < 1L }) {
                    throw MultiRegionDecodingException("Train ${id.rawValue}'s trail edges must be numbered from 1.")
                }
            } else if (trailEdges.isNotEmpty()) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue} has trail edges but is not on the track.",
                )
            }
            if (!movement.fits(position)) {
                throw MultiRegionDecodingException("Train ${id.rawValue}'s movement does not fit its position.")
            }
            if (!ScheduledStop.isTimetable(timetable)) {
                throw MultiRegionDecodingException("Train ${id.rawValue}'s timetable goes back in time.")
            }
            if (!ScheduledStop.isTimetable(timetable, period = timetablePeriod)) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue}'s timetable cannot repeat every ${timetablePeriod ?: 0L} seconds.",
                )
            }
            if (execution != null && !TrainEngine.executionFits(execution, timetable, timetablePeriod, position, movement)) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue}'s service does not fit its timetable, period, position and movement.",
                )
            }
            val visitsValid = trafficVisits.all { visit ->
                visit.stop in timetable.indices &&
                    visit.cycle >= 0L &&
                    (visit.cycle == 0L || (timetablePeriod != null && visit.cycle <= ScheduledStop.lastCycle(timetable, timetablePeriod))) &&
                    (visit.departure == null || visit.departure >= visit.arrival)
            }
            val visitKeys = trafficVisits.map { "${it.cycle}:${it.stop}:${it.station}" }.toSet()
            if (!visitsValid || visitKeys.size != trafficVisits.size) {
                throw MultiRegionDecodingException("Invalid or repeated traffic visit.")
            }
            if ((execution == null) != (times == null) || (execution != null && !times!!.fits(execution))) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue}'s service times are missing, or do not fit what its service is doing.",
                )
            }
            val run = times?.run
            if (run != null && !canBuildRunCurve(run, performance)) {
                throw MultiRegionDecodingException(
                    "Train ${id.rawValue}'s performance builds no curve for its run.",
                )
            }
            return Train(
                id = id,
                name = name,
                position = position,
                movement = movement,
                timetable = timetable,
                timetablePeriod = timetablePeriod,
                execution = execution,
                trafficVisits = trafficVisits,
                times = times,
                cars = cars,
                type = type,
                carPitch = carPitch,
                fareClass = fareClass,
                loadLimit = loadLimit,
                trailEdges = trailEdges,
                reservation = reservation,
                performance = performance,
                isDeadheading = isDeadheading,
                isStandingAside = isStandingAside,
            )
        }

        fun fromJson(
            text: String,
            canBuildRunCurve: (ServiceDwellRun, TrainPerformance) -> Boolean = { _, _ -> true },
        ): Train = fromJson(MultiRegionJson.parse(text), canBuildRunCurve)

        private fun asBool(value: JsonValue): Boolean =
            (value as? JsonValue.Bool ?: throw MultiRegionDecodingException("A boolean was expected.")).value
    }
}

/** Companion helpers for [Train] (`Train.swift`). */
internal object TrainEngine {
    /**
     * Structural validation matching `TimetableExecution.fits(timetable:period:position:movement:)`.
     */
    fun executionFits(
        execution: ServiceDwellExecution,
        timetable: List<ScheduledStop>,
        period: Long?,
        position: TrainCorePosition?,
        movement: TrainCoreMovement,
    ): Boolean {
        if (execution.stop !in timetable.indices || execution.cycle < 0L || position == null) return false
        if (execution.cycle > 0L) {
            if (period == null || execution.cycle > ScheduledStop.lastCycle(timetable, period)) return false
        }
        val mayHaveEnded = movement.remainingEdges.isEmpty() && (movement.end ?: position.offset) == position.offset
        return when (execution) {
            is ServiceDwellExecution.WaitingAtStop -> mayHaveEnded
            is ServiceDwellExecution.TravellingToStop -> execution.stop >= 1 || execution.cycle >= 1L
        }
    }

    fun encode(train: Train): String = MultiRegionJson.encode(train)

    fun decode(
        json: JsonValue,
        canBuildRunCurve: (ServiceDwellRun, TrainPerformance) -> Boolean = { _, _ -> true },
    ): Train = Train.fromJson(json, canBuildRunCurve)

    fun decode(
        text: String,
        canBuildRunCurve: (ServiceDwellRun, TrainPerformance) -> Boolean = { _, _ -> true },
    ): Train = Train.fromJson(text, canBuildRunCurve)
}
