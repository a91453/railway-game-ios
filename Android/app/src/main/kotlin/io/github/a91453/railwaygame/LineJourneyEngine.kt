package io.github.a91453.railwaygame

/*
 * Decision 2192 (Android port of Stage Q2a/Q2b/Q3/S5/W2b/W2c and decisions 31,
 * 40, 49, 58, 62, 172, 207, 309, 364, 703, 1050, 1701 and 1908): derived line
 * journeys, round-trip & ring-lap driving, intermediate switchback turnbacks,
 * trip timetables (revenue, ring, and deadhead), service-level resolution,
 * train-count / headway / segment-load planning, and flexible trip/deadhead
 * selection — a 1:1 port of `Sources/GameCore/Railway/LineJourney.swift`.
 *
 * Pure values, whole numbers only: all new types are nested inside
 * [LineJourneyEngine] to guarantee zero top-level symbol collisions. GameCore
 * remains the sole authority for a running game; change iOS first (tests lock
 * the Swift source).
 */

/** Derived line journey, timetable, and headway planning rules (`LineJourney.swift`). */
internal object LineJourneyEngine {
    /** Minimum headway in minutes (`ServiceLine.minimumHeadwayMinutes`). */
    const val MINIMUM_HEADWAY_MINUTES: Long = 2L

    /** Minutes in a day (`GameTime.minutesPerDay`). */
    const val MINUTES_PER_DAY: Long = 24L * 60L

    /** Maximum trains a day each way on one segment (`ServiceLine.segmentCapacity`). */
    const val SEGMENT_CAPACITY: Int = (MINUTES_PER_DAY / MINIMUM_HEADWAY_MINUTES).toInt()

    /** One leg of a line's journey (`LineLeg`). */
    data class LineLeg(
        val from: Int,
        val to: Int,
        val path: EmptyRunPlatPath,
        val seconds: Long,
    )

    /** A service's round trip or ring lap (`LineJourney`). */
    data class LineJourney(
        val start: TrainPosition,
        val legs: List<LineLeg>,
        val roundTripSeconds: Long,
        val isRing: Boolean = false,
        val intermediateTurnbacks: List<Int> = emptyList(),
        val dwellSeconds: Long = RealisticOperationEngine.DEFAULT_DWELL_SECONDS,
        val terminalDwellSeconds: Long = RealisticOperationEngine.TERMINAL_DWELL_MINUTES * GameTime.SECONDS_PER_MINUTE,
    ) {
        /** Round trip in whole minutes, rounded up (`LineJourney.roundTripMinutes`). */
        val roundTripMinutes: Long
            get() {
                val minute = GameTime.SECONDS_PER_MINUTE
                return roundTripSeconds / minute + if (roundTripSeconds % minute == 0L) 0L else 1L
            }
    }

    /** Empty run from a train's station to an end of its line (`LineTrip.DeadheadRun`, decisions 172 and 1701). */
    data class DeadheadRun(
        val from: StationID,
        val to: StationID,
        val seconds: Long,
        val turnsBack: Boolean = false,
        val onward: Long = 0L,
        val bound: StationID? = null,
    )

    /** One round trip or deadhead run a line sends a train on (`LineTrip`). */
    data class LineTrip(
        val turnsFirst: Boolean,
        val journey: LineJourney,
        val deadhead: DeadheadRun? = null,
        val fromLastCall: Boolean = false,
    ) {
        /**
         * Generates the trip's timetable sent out at [sentOutAt], or `null` if
         * any time would overflow `Long` (`LineTrip.timetable(calling:sentOutAt:)`).
         */
        fun timetable(stops: List<StationID>, sentOutAt: GameTime): List<ScheduledStop>? {
            if (deadhead != null) {
                val departure = LineRunsEngine.addReportingOverflow(sentOutAt.seconds, ServiceDwellEngine.TERMINAL_MINIMUM)
                    ?: return null
                val arrival = LineRunsEngine.addReportingOverflow(departure, deadhead.seconds)
                    ?: return null
                return listOf(
                    ScheduledStop(
                        station = deadhead.from,
                        arrival = sentOutAt,
                        departure = GameTime(departure),
                        reverses = turnsFirst,
                    ),
                    ScheduledStop(
                        station = deadhead.to,
                        arrival = GameTime(arrival),
                        departure = GameTime(arrival),
                        reverses = deadhead.turnsBack,
                    ),
                )
            }
            val legs = journey.legs
            if (journey.isRing) {
                val least = if (turnsFirst) ServiceDwellEngine.TERMINAL_MINIMUM else ServiceDwellEngine.MINIMUM
                val departure = LineRunsEngine.addReportingOverflow(sentOutAt.seconds, least) ?: return null
                val result = ArrayList<ScheduledStop>(legs.size + 1)
                result += ScheduledStop(
                    station = stops[legs[0].from],
                    arrival = sentOutAt,
                    departure = GameTime(departure),
                    reverses = turnsFirst,
                )
                var time = departure
                for ((index, leg) in legs.withIndex()) {
                    val dwell = if (index == legs.lastIndex) 0L else journey.dwellSeconds
                    val arrival = LineRunsEngine.addReportingOverflow(time, leg.seconds) ?: return null
                    val leaving = LineRunsEngine.addReportingOverflow(arrival, dwell) ?: return null
                    result += ScheduledStop(
                        station = stops[leg.to],
                        arrival = GameTime(arrival),
                        departure = GameTime(leaving),
                    )
                    time = leaving
                }
                return result
            }
            val farEnd = legs[legs.size / 2 - 1].to
            val departure = LineRunsEngine.addReportingOverflow(sentOutAt.seconds, ServiceDwellEngine.TERMINAL_MINIMUM)
                ?: return null
            val result = ArrayList<ScheduledStop>(legs.size + 1)
            result += ScheduledStop(
                station = stops[legs[0].from],
                arrival = sentOutAt,
                departure = GameTime(departure),
                reverses = turnsFirst,
            )
            var time = departure
            for ((index, leg) in legs.withIndex()) {
                val isLast = index == legs.lastIndex
                val isFarEnd = leg.to == farEnd
                val dwell = when {
                    isLast -> 0L
                    isFarEnd -> journey.terminalDwellSeconds
                    else -> journey.dwellSeconds
                }
                val arrival = LineRunsEngine.addReportingOverflow(time, leg.seconds) ?: return null
                val leaving = LineRunsEngine.addReportingOverflow(arrival, dwell) ?: return null
                result += ScheduledStop(
                    station = stops[leg.to],
                    arrival = GameTime(arrival),
                    departure = GameTime(leaving),
                    reverses = isLast || isFarEnd || (index + 1) in journey.intermediateTurnbacks,
                )
                time = leaving
            }
            return result
        }
    }

    /** Where along its line a train stands when a trip is made (`GameWorld.TripStart`, decision 172). */
    sealed interface TripStart {
        data object First : TripStart
        data object Last : TripStart
        data class RingStop(val stop: Int) : TripStart
    }

    /** Demand band of the day (`ServiceLevel`). */
    enum class ServiceLevel(override val rawValue: String) : MultiRegionRawValue {
        PEAK("peak"),
        OFF_PEAK("offPeak"),
        LOW("low"),
    }

    /** Operating window of a line (`ServiceWindow`). */
    sealed interface ServiceWindow {
        data object AllDay : ServiceWindow
        data class Hours(val open: Int, val close: Int) : ServiceWindow

        fun contains(minuteOfDay: Int): Boolean = when (this) {
            is AllDay -> true
            is Hours -> {
                val counted = if (minuteOfDay < open) minuteOfDay + 1440 else minuteOfDay
                open <= counted && counted < close
            }
        }
    }

    /** Daily schedule of service levels (`ServiceDay`). */
    data class ServiceDay(val bands: List<Band>) {
        data class Band(val start: Int, val level: ServiceLevel)

        fun level(atMinuteOfDay: Int): ServiceLevel = bands.last { it.start <= atMinuteOfDay }.level

        companion object {
            val STANDARD = ServiceDay(
                listOf(
                    Band(0, ServiceLevel.LOW),
                    Band(420, ServiceLevel.PEAK),
                    Band(600, ServiceLevel.OFF_PEAK),
                    Band(960, ServiceLevel.PEAK),
                    Band(1200, ServiceLevel.OFF_PEAK),
                    Band(1260, ServiceLevel.LOW),
                ),
            )
        }
    }

    /** Configured train counts per level (`TrainsInService`). */
    data class TrainsInService(val peak: Int = 0, val offPeak: Int = 0, val low: Int = 0) {
        operator fun get(level: ServiceLevel): Int = when (level) {
            ServiceLevel.PEAK -> peak
            ServiceLevel.OFF_PEAK -> offPeak
            ServiceLevel.LOW -> low
        }
    }

    /** Configured target headways per level (`TargetHeadways`). */
    data class TargetHeadways(val peak: Long? = null, val offPeak: Long? = null, val low: Long? = null) {
        operator fun get(level: ServiceLevel): Long? = when (level) {
            ServiceLevel.PEAK -> peak
            ServiceLevel.OFF_PEAK -> offPeak
            ServiceLevel.LOW -> low
        }
    }

    /** Pattern slice read by [LineJourneyEngine] (`LinePattern`). */
    data class PatternSnapshot(
        val calls: List<Int>,
        val routePreferences: List<LineRoutePreferenceEngine.LineRoutePreference> = emptyList(),
        val trainsInService: TrainsInService = TrainsInService(),
        val targetHeadways: TargetHeadways = TargetHeadways(),
        val trains: List<TrainID> = emptyList(),
    )

    /** Planned `(trains, headway)` for one service. */
    data class ServicePlan(val trains: Int, val headway: Long)

    /** Output of `ServiceLine.services(at:roundTrips:capacities:)`. */
    data class ServicesResult(val plans: List<ServicePlan?>, val loads: List<Int>)

    /** Service line snapshot read by [LineJourneyEngine] (`ServiceLine`). */
    data class ServiceLineSnapshot(
        val id: Long,
        val stops: List<StationID>,
        val isRing: Boolean = false,
        val isFreight: Boolean = false,
        val performance: RollingStockPerformance = RollingStockPerformance.STANDARD,
        val dwellSeconds: Long? = null,
        val window: ServiceWindow = ServiceWindow.Hours(360, 1440),
        val trainsInService: TrainsInService = TrainsInService(),
        val targetHeadways: TargetHeadways = TargetHeadways(),
        val routePreferences: List<LineRoutePreferenceEngine.LineRoutePreference> = emptyList(),
        val trains: List<TrainID> = emptyList(),
        val patterns: List<PatternSnapshot> = emptyList(),
        val runs: List<LineRunsEngine.LineRun> = emptyList(),
    ) {
        val serviceCount: Int get() = 1 + patterns.size
        val hasRuns: Boolean get() = runs.isNotEmpty()

        fun service(pattern: Int?): Int? = when {
            pattern == null -> 0
            pattern in patterns.indices -> pattern + 1
            else -> null
        }

        fun callsOfService(service: Int): List<Int> =
            if (service == 0) stops.indices.toList() else patterns[service - 1].calls

        fun routesOfService(service: Int): List<LineRoutePreferenceEngine.LineRoutePreference> =
            if (service == 0) routePreferences else patterns[service - 1].routePreferences

        fun ringDirection(of: TrainID): EmptyRunPlatRingDirection? {
            if (!isRing) return null
            val index = trains.indexOf(of)
            if (index < 0) return null
            return if (index % 2 == 0) EmptyRunPlatRingDirection.INNER else EmptyRunPlatRingDirection.OUTER
        }

        fun ringCalls(direction: EmptyRunPlatRingDirection, from: Int = 0): List<Int> = when (direction) {
            EmptyRunPlatRingDirection.INNER ->
                (from until stops.size).toList() + (0 until from).toList() + listOf(from)
            EmptyRunPlatRingDirection.OUTER ->
                (from downTo 0).toList() + (stops.size - 1 downTo from + 1).toList() + listOf(from)
        }

        fun ringCallsToFirst(direction: EmptyRunPlatRingDirection, from: Int): List<Int> {
            if (from <= 0) return ringCalls(direction)
            val toFirst = when (direction) {
                EmptyRunPlatRingDirection.INNER -> (from until stops.size).toList()
                EmptyRunPlatRingDirection.OUTER -> (from downTo 1).toList()
            }
            return toFirst + ringCalls(direction)
        }

        fun asRealisticOpLine(): RealisticOpLine =
            RealisticOpLine(performance = performance, dwellSeconds = dwellSeconds, isFreight = isFreight)

        fun asRunsLine(): LineRunsEngine.ServiceLineSnapshot =
            LineRunsEngine.ServiceLineSnapshot(
                id = id,
                stops = stops,
                isRing = isRing,
                patternCount = patterns.size,
                performance = performance,
                trains = trains,
                routePreferences = routePreferences,
                runs = runs,
            )

        /** Exact port of `ServiceLine.services(at:roundTrips:capacities:)`. */
        fun services(
            level: ServiceLevel,
            roundTrips: List<Long?>,
            capacities: List<LineCapacityEngine.ServiceCapacityProfile?>? = null,
        ): ServicesResult {
            if (hasRuns) {
                val segments = if (isRing) stops.size else stops.size - 1
                if (roundTrips.firstOrNull() == null || trains.isEmpty()) {
                    return ServicesResult(listOf(null), List(segments) { 0 })
                }
                val gap = asRunsLine().runHeadway
                return ServicesResult(
                    plans = listOf(ServicePlan(trains = trains.size, headway = gap)),
                    loads = List(segments) { loadOfHeadway(gap) },
                )
            }
            if (isRing) {
                val lap = roundTrips.firstOrNull()
                val plan = lap?.let {
                    ringService(trainsInService, targetHeadways, level, it, capacities?.firstOrNull())
                } ?: return ServicesResult(listOf(null), List(stops.size) { 0 })
                return ServicesResult(
                    plans = listOf(plan),
                    loads = List(stops.size) { loadOfHeadway(plan.headway) },
                )
            }
            val loads = IntArray(stops.size - 1)
            val occupied = LongArray(stops.size - 1)
            val day = MINUTES_PER_DAY * GameTime.SECONDS_PER_MINUTE
            val plans = ArrayList<ServicePlan?>(roundTrips.size)
            for ((service, roundTrip) in roundTrips.withIndex()) {
                val counts = if (service == 0) trainsInService else patterns[service - 1].trainsInService
                val targets = if (service == 0) targetHeadways else patterns[service - 1].targetHeadways
                val calls = callsOfService(service)
                val spanStart = calls[0]
                val spanEnd = calls.last()
                val capacity = capacities?.get(service)
                val wanted = if (roundTrip != null) {
                    singleService(counts, targets, level, roundTrip, capacity)
                } else {
                    null
                }
                if (roundTrip == null || wanted == null) {
                    plans += null
                    continue
                }
                var room = Int.MAX_VALUE
                for (seg in spanStart until spanEnd) {
                    room = minOf(room, SEGMENT_CAPACITY - loads[seg])
                }
                var fits = 0
                var tooMany = wanted.trains + 1
                while (tooMany - fits > 1) {
                    val middle = fits + (tooMany - fits) / 2
                    val gap = headwayOf(middle, roundTrip, targets[level])
                    val singleFits = capacity?.let { profile ->
                        profile.work.indices.all { seg ->
                            LineCapacityEngine.ServiceCapacityProfile.usage(profile.work[seg], headway = gap) <=
                                day - occupied[seg]
                        }
                    } ?: true
                    if (loadOfHeadway(gap) <= room && singleFits) {
                        fits = middle
                    } else {
                        tooMany = middle
                    }
                }
                if (fits <= 0) {
                    plans += null
                    continue
                }
                val headway = headwayOf(fits, roundTrip, targets[level])
                for (seg in spanStart until spanEnd) {
                    loads[seg] += loadOfHeadway(headway)
                }
                if (capacity != null) {
                    for (seg in capacity.work.indices) {
                        occupied[seg] += LineCapacityEngine.ServiceCapacityProfile.usage(capacity.work[seg], headway = headway)
                    }
                }
                plans += ServicePlan(trains = fits, headway = headway)
            }
            return ServicesResult(plans = plans, loads = loads.toList())
        }
    }

    /** Train snapshot read by [LineJourneyEngine]. */
    data class TrainSnapshot(
        val id: TrainID,
        val placement: LineRunsEngine.TrainPlacement? = null,
    )

    /** World snapshot read by [LineJourneyEngine]. */
    data class WorldSnapshot(
        val lines: List<ServiceLineSnapshot> = emptyList(),
        val serviceDay: ServiceDay = ServiceDay.STANDARD,
        val isTrafficControlEnabled: Boolean = false,
        val realisticOperation: Boolean = false,
    ) {
        fun line(id: Long): ServiceLineSnapshot? = lines.firstOrNull { it.id == id }
    }

    /** External network, pathing, capacity, and empty-run callbacks for [LineJourneyEngine]. */
    interface JourneyOps {
        fun berths(of: StationID, length: Long): List<EmptyRunPlatBerth>

        fun linePath(
            line: ServiceLineSnapshot,
            from: Int,
            to: Int,
            start: TrainPosition,
            length: Long,
            routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
        ): EmptyRunPlatPath?

        fun matchedRoutes(
            journey: LineJourney,
            routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
            start: LineRunsEngine.TrainPlacement,
        ): Int

        fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement

        fun placementAfter(
            placement: LineRunsEngine.TrainPlacement,
            path: EmptyRunPlatPath,
        ): LineRunsEngine.TrainPlacement

        fun speedLimits(
            from: LineRunsEngine.TrainPlacement,
            along: EmptyRunPlatPath,
            below: Long,
        ): List<TrackSpeedLimit> = emptyList()

        fun capacityLayout(of: ServiceLineSnapshot): LineCapacityEngine.LineCapacityLayout =
            LineCapacityEngine.LineCapacityLayout(emptyList(), emptySet())

        fun capacityProfile(
            of: ServiceLineSnapshot,
            service: Int,
            journey: LineJourney,
            layout: LineCapacityEngine.LineCapacityLayout,
            outer: LineJourney?,
        ): LineCapacityEngine.ServiceCapacityProfile =
            LineCapacityEngine.ServiceCapacityProfile(emptyList(), MINIMUM_HEADWAY_MINUTES, false)

        fun emptyRun(
            line: ServiceLineSnapshot,
            train: TrainSnapshot,
            targets: List<StationID>,
        ): LineTrip? = null
    }

    /** Minute of the day `0..<1440`, matching Swift's `GameTime.minuteOfDay`. */
    fun minuteOfDay(time: GameTime): Int {
        val minute = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_MINUTE) % MINUTES_PER_DAY
        return (if (minute < 0L) minute + MINUTES_PER_DAY else minute).toInt()
    }

    /** `GameWorld.serviceLevel(of:at:)` by line ID. */
    fun serviceLevel(world: WorldSnapshot, lineId: Long, at: GameTime): ServiceLevel? {
        val line = world.line(lineId) ?: return null
        return serviceLevel(world, line, at)
    }

    /** `GameWorld.serviceLevel(of:at:)` on a line snapshot. */
    fun serviceLevel(world: WorldSnapshot, line: ServiceLineSnapshot, at: GameTime): ServiceLevel? {
        val minute = minuteOfDay(at)
        if (!line.window.contains(minute)) return null
        return world.serviceDay.level(minute)
    }

    /** `GameWorld.serviceLevels(at:)`. */
    fun serviceLevels(world: WorldSnapshot, at: GameTime): List<ServiceLevel?> =
        world.lines.map { serviceLevel(world, it, at) }

    /** `GameWorld.lineJourney(_:pattern:)`. */
    fun lineJourney(
        world: WorldSnapshot,
        lineId: Long,
        pattern: Int? = null,
        ops: JourneyOps,
    ): LineJourney? {
        val line = world.line(lineId) ?: return null
        val service = line.service(pattern) ?: return null
        return journey(world, line, service, ops = ops)
    }

    /** `GameWorld.ringJourney(_:way:)` (decision 1908). */
    fun ringJourney(
        world: WorldSnapshot,
        lineId: Long,
        way: EmptyRunPlatRingDirection,
        ops: JourneyOps,
    ): LineJourney? {
        val line = world.line(lineId) ?: return null
        if (!line.isRing) return null
        return journey(world, line, service = 0, direction = way, ops = ops)
    }

    /** `GameWorld.journey(of:service:direction:)`. */
    fun journey(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        service: Int,
        direction: EmptyRunPlatRingDirection = EmptyRunPlatRingDirection.INNER,
        ops: JourneyOps,
    ): LineJourney? = roundTrip(
        world = world,
        line = line,
        calls = line.callsOfService(service),
        routes = line.routesOfService(service),
        direction = direction,
        ops = ops,
    )

    /** `GameWorld.roundTrip(of:calling:routes:direction:)`. */
    fun roundTrip(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        calls: List<Int>,
        routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
        direction: EmptyRunPlatRingDirection = EmptyRunPlatRingDirection.INNER,
        ops: JourneyOps,
    ): LineJourney? {
        val first = line.stops[calls[0]]
        val starts = ops.berths(first, length = 0L).map { TrainPosition.OnEdge(it.traversal, it.offset) }
        var best: LineJourney? = null
        var mostMatched = -1
        for (start in starts) {
            val placement = LineRunsEngine.TrainPlacement(position = start, trailEdges = emptyList(), length = 0L)
            val driven = if (line.isRing) {
                driveLap(world, line, line.ringCalls(direction), placement, routes, ops)
            } else {
                drive(world, line, calls, placement, routes, ops)
            } ?: continue
            val matched = ops.matchedRoutes(driven, routes, placement)
            if (matched > mostMatched || (matched == mostMatched && (best == null || driven.roundTripSeconds < best.roundTripSeconds))) {
                best = driven
                mostMatched = matched
            }
        }
        return best
    }

    /** `GameWorld.lineMaximumTrains(_:pattern:)`. */
    fun lineMaximumTrains(
        world: WorldSnapshot,
        lineId: Long,
        pattern: Int? = null,
        ops: JourneyOps,
    ): Int? {
        val line = world.line(lineId) ?: return null
        val service = line.service(pattern) ?: return null
        val j = journey(world, line, service, ops = ops) ?: return null
        val layout = ops.capacityLayout(line)
        if (layout.blocks.isNotEmpty()) {
            val outer = if (line.isRing) journey(world, line, service, EmptyRunPlatRingDirection.OUTER, ops) else null
            return ops.capacityProfile(line, service, j, layout, outer)
                .maximum(roundTrip = j.roundTripMinutes, ring = j.isRing)
        }
        val eachWay = maxOf(1L, j.roundTripMinutes / MINIMUM_HEADWAY_MINUTES).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()
        return if (j.isRing) Math.multiplyExact(eachWay, 2) else eachWay
    }

    /** `GameWorld.lineTrainsInService(_:at:pattern:)`. */
    fun lineTrainsInService(
        world: WorldSnapshot,
        lineId: Long,
        level: ServiceLevel,
        pattern: Int? = null,
        ops: JourneyOps,
    ): Int? {
        val data = serviceRoundTrips(world, lineId, pattern, ops) ?: return null
        if (data.roundTrips[data.service] == null) return null
        return data.line.services(level, data.roundTrips, data.capacities).plans[data.service]?.trains ?: 0
    }

    /** `GameWorld.lineHeadway(_:at:pattern:)`. */
    fun lineHeadway(
        world: WorldSnapshot,
        lineId: Long,
        level: ServiceLevel,
        pattern: Int? = null,
        ops: JourneyOps,
    ): Long? {
        val data = serviceRoundTrips(world, lineId, pattern, ops) ?: return null
        return data.line.services(level, data.roundTrips, data.capacities).plans[data.service]?.headway
    }

    /** `GameWorld.lineSegmentLoads(_:at:)`. */
    fun lineSegmentLoads(
        world: WorldSnapshot,
        lineId: Long,
        level: ServiceLevel,
        ops: JourneyOps,
    ): List<Int>? {
        val line = world.line(lineId) ?: return null
        val journeys = (0 until line.serviceCount).map { journey(world, line, it, ops = ops) }
        val capacities = capacityProfiles(world, line, journeys, ops)
        return line.services(level, journeys.map { it?.roundTripMinutes }, capacities).loads
    }

    /** `GameWorld.trip(of:service:for:from:)`. */
    fun trip(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        service: Int,
        train: TrainSnapshot,
        from: TripStart = TripStart.First,
        ops: JourneyOps,
    ): LineTrip? {
        val placement = train.placement ?: return null
        val calls = line.callsOfService(service)
        val routes = line.routesOfService(service)
        val turnedPlacement = ops.turnedRound(placement)
        val ahead: LineJourney?
        val turned: LineJourney?
        if (line.isRing) {
            val way = line.ringDirection(train.id) ?: EmptyRunPlatRingDirection.INNER
            val lap = if (from is TripStart.RingStop) line.ringCallsToFirst(way, from.stop) else line.ringCalls(way)
            ahead = driveLap(world, line, lap, placement, routes, ops)
            turned = driveLap(world, line, lap, turnedPlacement, routes, ops)
        } else {
            val order = if (from == TripStart.Last) calls.asReversed() else calls
            ahead = drive(world, line, order, placement, routes, ops)
            turned = drive(world, line, order, turnedPlacement, routes, ops)
        }
        if (turned != null) {
            val preferTurned = if (ahead == null) {
                true
            } else {
                val a = ops.matchedRoutes(ahead, routes, placement)
                val b = ops.matchedRoutes(turned, routes, turnedPlacement)
                b > a || (b == a && turned.roundTripSeconds < ahead.roundTripSeconds)
            }
            if (preferTurned) return LineTrip(turnsFirst = true, journey = turned)
        }
        return ahead?.let { LineTrip(turnsFirst = false, journey = it) }
    }

    /** `GameWorld.deadheadTrip(of:service:for:toFirstCallOnly:)` (decisions 58 and 172). */
    fun deadheadTrip(
        line: ServiceLineSnapshot,
        service: Int,
        train: TrainSnapshot,
        toFirstCallOnly: Boolean = false,
        ops: JourneyOps,
    ): LineTrip? {
        if (line.isRing && !toFirstCallOnly) return null
        val calls = line.callsOfService(service)
        val ends = if (toFirstCallOnly) {
            listOf(line.stops[calls[0]])
        } else {
            listOf(line.stops[calls[0]], line.stops[calls.last()])
        }
        return ops.emptyRun(line, train, ends)
    }

    /** `GameWorld.drive(_:calling:from:routes:)`. */
    fun drive(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        calls: List<Int>,
        start: LineRunsEngine.TrainPlacement,
        routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
        ops: JourneyOps,
    ): LineJourney? {
        val farEnd = calls.last()
        val order = calls + calls.dropLast(1).asReversed()
        var placement = start
        val legs = ArrayList<LineLeg>(order.size - 1)
        val turnbacks = ArrayList<Int>()
        val realisticWorld = RealisticOpWorld(realisticOperation = world.realisticOperation)
        val realisticLine = line.asRealisticOpLine()
        val dwell = RealisticOperationEngine.dwellSeconds(realisticWorld, realisticLine)
        val terminalDwell = RealisticOperationEngine.terminalDwellSeconds(realisticWorld, realisticLine)
        var seconds = Math.addExact(
            Math.multiplyExact(terminalDwell, 2L),
            Math.multiplyExact(dwell, 2L * (calls.size - 2).toLong()),
        )
        for (i in 0 until order.size - 1) {
            val from = order[i]
            val to = order[i + 1]
            if (from == farEnd) {
                placement = ops.turnedRound(placement)
            }
            var chosen = ops.linePath(line, from, to, placement.position, placement.length, routes)
            if (chosen == null && world.isTrafficControlEnabled && from != calls[0] && from != farEnd) {
                val reverse = ops.turnedRound(placement)
                val path = ops.linePath(line, from, to, reverse.position, reverse.length, routes)
                if (path != null) {
                    placement = reverse
                    chosen = path
                    turnbacks += legs.size
                }
            }
            val path = chosen ?: return null
            var legSeconds = 0L
            if (path.distance > 0L) {
                val limits = ops.speedLimits(placement, path, line.performance.topSpeed)
                legSeconds = RealisticOperationEngine.plannedSeconds(realisticWorld, path.distance, realisticLine, limits)
                    ?: return null
            }
            seconds = LineRunsEngine.addReportingOverflow(seconds, legSeconds) ?: return null
            legs += LineLeg(from = from, to = to, path = path, seconds = legSeconds)
            placement = ops.placementAfter(placement, path)
        }
        return LineJourney(
            start = start.position,
            legs = legs,
            roundTripSeconds = seconds,
            isRing = false,
            intermediateTurnbacks = turnbacks,
            dwellSeconds = dwell,
            terminalDwellSeconds = terminalDwell,
        )
    }

    /** `GameWorld.driveLap(_:calling:from:routes:)` (decision 49). */
    fun driveLap(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        calls: List<Int>,
        start: LineRunsEngine.TrainPlacement,
        routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
        ops: JourneyOps,
    ): LineJourney? {
        var placement = start
        val legs = ArrayList<LineLeg>(calls.size - 1)
        val realisticWorld = RealisticOpWorld(realisticOperation = world.realisticOperation)
        val realisticLine = line.asRealisticOpLine()
        val dwell = RealisticOperationEngine.dwellSeconds(realisticWorld, realisticLine)
        var seconds = Math.multiplyExact(dwell, (calls.size - 1).toLong())
        for (i in 0 until calls.size - 1) {
            val from = calls[i]
            val to = calls[i + 1]
            val path = ops.linePath(line, from, to, placement.position, placement.length, routes) ?: return null
            var legSeconds = 0L
            if (path.distance > 0L) {
                val limits = ops.speedLimits(placement, path, line.performance.topSpeed)
                legSeconds = RealisticOperationEngine.plannedSeconds(realisticWorld, path.distance, realisticLine, limits)
                    ?: return null
            }
            seconds = LineRunsEngine.addReportingOverflow(seconds, legSeconds) ?: return null
            legs += LineLeg(from = from, to = to, path = path, seconds = legSeconds)
            placement = ops.placementAfter(placement, path)
        }
        return LineJourney(
            start = start.position,
            legs = legs,
            roundTripSeconds = seconds,
            isRing = true,
            dwellSeconds = dwell,
            terminalDwellSeconds = RealisticOperationEngine.terminalDwellSeconds(realisticWorld, realisticLine),
        )
    }

    private data class ServiceRoundTripsData(
        val line: ServiceLineSnapshot,
        val service: Int,
        val roundTrips: List<Long?>,
        val capacities: List<LineCapacityEngine.ServiceCapacityProfile?>,
    )

    private fun serviceRoundTrips(
        world: WorldSnapshot,
        lineId: Long,
        pattern: Int?,
        ops: JourneyOps,
    ): ServiceRoundTripsData? {
        val line = world.line(lineId) ?: return null
        val service = line.service(pattern) ?: return null
        val journeys = (0..service).map { journey(world, line, it, ops = ops) }
        return ServiceRoundTripsData(
            line = line,
            service = service,
            roundTrips = journeys.map { it?.roundTripMinutes },
            capacities = capacityProfiles(world, line, journeys, ops),
        )
    }

    private fun capacityProfiles(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        journeys: List<LineJourney?>,
        ops: JourneyOps,
    ): List<LineCapacityEngine.ServiceCapacityProfile?> {
        val layout = ops.capacityLayout(line)
        if (layout.blocks.isEmpty()) return List(journeys.size) { null }
        val outer = if (line.isRing) journey(world, line, 0, EmptyRunPlatRingDirection.OUTER, ops) else null
        return journeys.mapIndexed { service, j ->
            j?.let { ops.capacityProfile(line, service, it, layout, outer) }
        }
    }

    private fun singleService(
        counts: TrainsInService,
        targets: TargetHeadways,
        level: ServiceLevel,
        roundTrip: Long,
        capacity: LineCapacityEngine.ServiceCapacityProfile?,
    ): ServicePlan? {
        val maximum = capacity?.maximum(roundTrip = roundTrip, ring = false)
            ?: maxOf(1L, roundTrip / MINIMUM_HEADWAY_MINUTES).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()
        val target = targets[level]
        val count = if (target != null) {
            minOf(
                LineRunsEngine.dividedRoundingUp(roundTrip, target).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt(),
                maximum,
            )
        } else {
            minOf(counts[level], maximum)
        }
        if (count <= 0) return null
        return ServicePlan(trains = count, headway = headwayOf(count, roundTrip, target))
    }

    private fun ringService(
        counts: TrainsInService,
        targets: TargetHeadways,
        level: ServiceLevel,
        lap: Long,
        capacity: LineCapacityEngine.ServiceCapacityProfile?,
    ): ServicePlan? {
        val maximum = capacity?.let { it.maximum(roundTrip = lap, ring = true) / 2 }
            ?: maxOf(1L, lap / MINIMUM_HEADWAY_MINUTES).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()
        val target = targets[level]
        val eachWay = if (target != null) {
            minOf(
                LineRunsEngine.dividedRoundingUp(lap, target).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt(),
                maximum,
            )
        } else {
            minOf(counts[level] / 2, maximum)
        }
        if (eachWay <= 0) return null
        return ServicePlan(trains = Math.multiplyExact(2, eachWay), headway = headwayOf(eachWay, lap, target))
    }

    private fun headwayOf(trains: Int, roundTrip: Long, target: Long?): Long {
        val shared = LineRunsEngine.dividedRoundingUp(roundTrip, trains.toLong())
        return maxOf(target ?: shared, shared)
    }

    private fun loadOfHeadway(headway: Long): Int =
        LineRunsEngine.dividedRoundingUp(MINUTES_PER_DAY, headway).toInt()
}
