package io.github.a91453.railwaygame

/*
 * Decision 2188 (iOS decisions 34, 36, 68, 69, 137, 149, 154, 155, 162, 168,
 * 174, 207, 211, 217, 275, 319, 328, 332, 361, 400, 470, 490, 504, 506, 533,
 * 535, 614, 695, 706, 730, 828, 951, 970, 1101, 1138, 1236 and 1250):
 * passenger demand, OD apportionment, hourly and timed-event curves, network
 * and direct release plans, fractional minute-by-minute release, route balance
 * allocation, unserved-passenger abandonment, pattern reindexing and save
 * validation. A 1:1 port of GameCore's `Passenger/PassengerDemand.swift`.
 *
 * Reuses [StationDemand], [StationDemandEngine], [StationPassengers],
 * [WaitingGroup], [DemandRemainder], [PassengerLedger], [PassengerTrip],
 * [PaxJourney], [PaxJourneyLeg], [PaxJourneyDirection], [PaxJourneyRoutingMode],
 * [PaxJourneyRouteBalance], [PaxRoute], [PaxRouteChoice], [PaxRouteCacheGraph],
 * [PaxRouteCacheMemo], [PaxRouteCachePair], [PaxRouteSearches],
 * [PaxLegFlowChoice], [PaxLegFlowPlan], [PassengerRoutesEngine],
 * [PassengerCrowdingEngine], [PaxCrowdingWindow], [PaxCrowdingDay],
 * [PaxCrowdingPath], [PaxCrowdingLeg], [PaxCrowdingRoute], [PaxCrowdingSegment],
 * [CivicRidersEngine], [DistanceDemandEngine], [DemandEvent],
 * [DemandEventSchedule], [HolidayDisruptions], [ModeShift], [EconomyMode],
 * [FareRules], [Tourism], [Attraction], [TouristFlows], [TourismEngine],
 * [SubsidiaryDemandKind], [ServiceLevelKind], [GameError], [GameErrorOutcome],
 * [CatalogPlanPoint], [GameTime] and [Money].
 *
 * Pure values, whole numbers only: what Swift mutates on `GameWorld`, this
 * takes as immutable values and returns as new values. GameCore stays the one
 * authority for a world's passengers, and nothing in the app reads this yet.
 * Where Swift traps on overflow this throws [ArithmeticException]. Change iOS
 * first: the tests read the Swift source directly.
 */

/** Station passenger operation mode (iOS `StationOperationMode`). */
internal enum class PaxDemandStationOperationMode(override val rawValue: String) : MultiRegionRawValue {
    NORMAL_FLOW("normalFlow"),
    FLOW_CONTROL("flowControl"),
    CLOSED("closed"),
    ;

    /** Whether new passengers may set out from the station. */
    val allowsEntry: Boolean get() = this == NORMAL_FLOW

    /** Whether passengers may board, alight, change or arrive here. */
    val allowsService: Boolean get() = this != CLOSED
}

/** One station as read by [PassengerDemandEngine]. */
internal data class PaxDemandStation(
    val id: Long,
    val point: CatalogPlanPoint,
    val operationMode: PaxDemandStationOperationMode = PaxDemandStationOperationMode.NORMAL_FLOW,
    /** Waiting passenger capacity (4,000 unexpanded, 8,000 concourse, 16,000 hall; more with links between storeys). */
    val capacity: Long = StationPassengers.CAPACITY,
)

/** One riding group aboard a train (subset of iOS `RidingGroup` needed for ledger & pattern reindexing). */
internal data class PaxDemandRidingGroup(
    val origin: Long,
    val destination: Long,
    val count: Long,
    val journey: PaxJourney? = null,
)

/** One train's riders (subset of iOS `TrainRiders`). */
internal data class PaxDemandTrainRiders(
    val train: Long,
    val groups: List<PaxDemandRidingGroup>,
)

/** One bought line record as read by [PassengerDemandEngine.linesNotYetRunning]. */
internal data class PaxDemandAcquisition(
    val line: Long?,
    val day: Long,
)

/** One direct coach rival between two stations (iOS `CoachLink` minimal cost value). */
internal data class PaxDemandCoachRival(
    val cost: Long,
)

/** One line as read by [PassengerDemandEngine]. */
internal data class PaxDemandLine(
    val id: Long,
    val isFreight: Boolean = false,
    val isRing: Boolean = false,
    val hasRuns: Boolean = false,
    val stops: List<Long>,
    val serviceCount: Int = 1,
    val window: PaxCrowdingWindow = PaxCrowdingWindow.AllDay,
    /** Days each run of the line has last run (for [PassengerDemandEngine.linesNotYetRunning]). */
    val runDays: List<Long> = emptyList(),
    /** Whether a run serves from stop index `from` to `to` (iOS `ServiceLine.runsServe(from:to:)`). */
    val runsServe: (from: Int, to: Int) -> Boolean = { _, _ -> true },
    /** Whether a ring run serves from `from` to `to` going `way` (iOS `ServiceLine.runsServe(from:to:way:)`). */
    val runsServeRing: (from: Int, to: Int, way: PaxRouteRingDirection) -> Boolean = { _, _, _ -> false },
    /** Whether a ring line runs in `way` (iOS `ServiceLine.ringWayRuns(_:)`). */
    val ringWayRuns: (PaxRouteRingDirection) -> Boolean = { true },
    /** Stop indices of a ring's full lap in `way` (iOS `ServiceLine.ringCalls(_:)`). */
    val ringCalls: (PaxRouteRingDirection) -> List<Int> = { direction ->
        when (direction) {
            PaxRouteRingDirection.INNER -> stops.indices.toList() + 0
            PaxRouteRingDirection.OUTER -> listOf(0) + (stops.lastIndex downTo 1).toList() + 0
        }
    },
    /** Stop indices called at by `service` (iOS `ServiceLine.calls(ofService:)`). */
    val callsOfService: (service: Int) -> List<Int> = { stops.indices.toList() },
    /** Whether `service` has a journey (for ring, inner lap) and a planned headway at `level`. */
    val hasJourneyForService: (service: Int) -> Boolean = { true },
    val hasOuterRingJourney: () -> Boolean = { true },
    val serviceHeadway: (service: Int, level: ServiceLevelKind) -> Long? = { _, _ -> 10L },
    /** Whether this line is a high-speed line (for coach rival comparison). */
    val isHighSpeed: Boolean = false,
) {
    /** Maps pattern index (`null` -> 0, `p` -> `p + 1`) if within `0..<serviceCount` (iOS `ServiceLine.service(_:)`). */
    fun serviceIndex(pattern: Long?): Int? {
        if (pattern == null) return if (serviceCount > 0) 0 else null
        if (pattern < 0L || pattern >= Int.MAX_VALUE.toLong()) return null
        val index = pattern.toInt() + 1
        return index.takeIf { it in 0..<serviceCount }
    }
}

/** Key identifying one line's own service or pattern (iOS `GameWorld.ScheduledService`). */
internal data class PaxDemandScheduledService(
    val line: Long,
    val pattern: Long?,
)

/** Per-advance cache of whether each service runs (subset of iOS `GameWorld.DispatchMemo`). */
internal class PaxDemandDispatchMemo(
    val scheduledServices: MutableMap<PaxDemandScheduledService, Boolean> = HashMap(),
)

/**
 * Precomputed world-wide inputs shared across repeated daily/hourly demand
 * queries on one immutable world snapshot (iOS `DailyDemandContext`, decisions 1236 & 1250).
 */
internal data class PaxDemandDailyContext(
    val network: Boolean,
    val graph: PaxRouteCacheGraph?,
    val precomputedMemo: PaxRouteCacheMemo<PaxRouteChoice>?,
    val tourists: TouristFlows,
    val typhoons: Map<Long, Long>,
    val rivals: Map<Long, Map<Long, PaxDemandCoachRival>>,
    val classKeeps: Map<Long, Long>,
    val serviceStations: Set<Long>,
    val attractions: Map<Long, Long>,
    val timedEvents: Map<Long, DemandEvent>,
    val isWeekend: Boolean,
)

/**
 * One OD pair's daily demand breakdown from an origin (iOS `GameWorld.DemandDetail`).
 */
internal data class PaxDemandDetail(
    val destination: Long,
    val trips: Long,
    val trip: PassengerTrip,
    val tooExpensive: Long,
    val switched: Long,
    val byCoach: Long,
    val route: PaxRoute?,
)

/** One route choice inside a compiled passenger plan (iOS `PassengerPlan.Choice`). */
internal data class PaxDemandPlanChoice(
    val journey: PaxJourney,
    val weight: Long,
)

/** One origin–destination flow inside a compiled passenger plan (iOS `PassengerPlan.Flow`). */
internal data class PaxDemandPlanFlow(
    val origin: Long,
    val record: Int,
    val destination: Long,
    val trip: PassengerTrip,
    val choices: List<PaxDemandPlanChoice>,
)

/**
 * Every OD flow that releases passengers and its 24 hourly counts
 * (iOS `GameWorld.PassengerPlan`).
 */
internal data class PaxDemandPlan(
    val flows: List<PaxDemandPlanFlow>,
    /** 24 entries per flow, in the order of [flows]. */
    val hourly: List<Long>,
) {
    /** Bridges to decision 2177/2183's [PassengerLegFlowsEngine]. */
    fun toLegFlowPlan(): PaxLegFlowPlan = PaxLegFlowPlan(
        pairs = flows.map { flow ->
            PaxLegFlowPair(
                origin = flow.origin,
                destination = flow.destination,
                trip = flow.trip,
                choices = flow.choices.map { PaxLegFlowChoice(it.journey, it.weight) },
            )
        },
        hourly = hourly,
    )
}

/**
 * Everything a network release plan depends on (iOS `GameWorld.PassengerPlanKey`).
 * Represented as value-comparable snapshots matching every stored property in Swift.
 */
internal data class PaxDemandPlanKey(
    val linesSignature: Any?,
    val stations: List<PaxDemandStation>,
    val networkSignature: Any?,
    val trafficControl: Boolean,
    val trains: List<Long>,
    val trainLengths: List<Long>,
    val trainCapacities: List<Long>,
    val trainFareClasses: List<Long>,
    val serviceDay: PaxCrowdingDay,
    val levels: List<ServiceLevelKind?>,
    val records: List<Long>,
    val demands: List<StationDemand?>,
    val economyMode: EconomyMode,
    val fareRules: FareRules?,
    val fareBaseline: Money,
    val day: Long?,
    val weeklyDemand: Boolean,
    val tidalDemand: Boolean,
    val modeShift: ModeShift?,
    val demandEvents: DemandEventSchedule?,
    val disruptions: HolidayDisruptions?,
    val distanceDemand: Boolean,
    val outsideConnections: Boolean,
    val farDemand: Boolean,
    val tourism: Tourism?,
    val tourismStars: List<Long>,
    val realisticOperation: Boolean,
    val curveSpeedLimits: Boolean,
    val busFeeders: List<Long>,
)

/**
 * Cached passenger plan and invalidation metadata (iOS `GameWorld.PassengerPlanCache`).
 * Note: in Swift, `PassengerPlanCache.==` always returns `true` for `GameWorld` equality;
 * here structural equality is preserved on values so cache contents can be inspected directly.
 */
internal data class PaxDemandPlanCache(
    /** `false` until worked out (`nil` outer optional in Swift); `true` once computed (even if [plan] is `null`). */
    val hasPlan: Boolean = false,
    val plan: PaxDemandPlan? = null,
    val key: PaxDemandPlanKey? = null,
    val day: Long? = null,
    val stars: List<Long> = emptyList(),
    val temples: List<Attraction> = emptyList(),
    val civic: List<Long> = emptyList(),
    val airports: List<Long?> = emptyList(),
    val coaches: List<Long?> = emptyList(),
)

/** One call's release state: the compiled plan and per-flow remainders in 1/3600ths (iOS `GameWorld.PassengerRelease`). */
internal data class PaxDemandRelease(
    val plan: PaxDemandPlan,
    val remainders: List<Long>,
)

/** External-subsystem callbacks plugged into [PaxDemandWorld]. */
internal data class PaxDemandHooks(
    val buildRouteGraph: (() -> PaxRouteCacheGraph)? = null,
    val holidayBoost: (day: Long) -> Long? = { null },
    val transitDisruptionDemandBoost: (day: Long) -> Long = { 0L },
    val weatherDrop: (day: Long, station: Long) -> Long = { _, _ -> 0L },
    val demandMultiplier: (station: Long, day: Long) -> Long = { _, _ -> 1_000L },
    val timedDemandEvents: (day: Long) -> Map<Long, DemandEvent> = { emptyMap() },
    val typhoonMultipliers: () -> Map<Long, Long> = { emptyMap() },
    val distancedTrips: (trips: Long, origin: Long, destination: Long) -> Long = { trips, _, _ -> trips },
    val farWeight: (weight: Long, origin: Long, destination: Long) -> Long = { weight, _, _ -> weight },
    val fareDemandFactor: (origin: Long, destination: Long) -> Long? = { _, _ -> null },
    val fareClassKeeps: () -> Map<Long, Long> = { emptyMap() },
    val intercityTrips: (
        origin: Long,
        originDemand: StationDemand,
        destination: Long,
        destinationDemand: StationDemand,
        typhoons: Map<Long, Long>,
    ) -> Long = { _, _, _, _, _ -> 0L },
    val modeShiftKept: (trips: Long, origin: Long, destination: Long, minutes: Long) -> Long = { trips, _, _, _ -> trips },
    val coachRivals: () -> Map<Long, Map<Long, PaxDemandCoachRival>> = { emptyMap() },
    val coachKept: (
        trips: Long,
        origin: Long,
        destination: Long,
        minutes: Long,
        highSpeed: Boolean,
        rival: PaxDemandCoachRival,
    ) -> Long = { trips, _, _, _, _, _ -> trips },
    val areLinkedForTransfer: (Long, Long) -> Boolean = { _, _ -> false },
    val passengerExtraFlows: (day: Long, reaches: (Long, Long) -> Boolean) -> TouristFlows = { _, _ -> TouristFlows() },
    val companySightAttractions: () -> List<Attraction> = { emptyList() },
    val tourismStars: () -> List<Long> = { emptyList() },
    val refreshLandDemand: (PaxDemandWorld) -> PaxDemandWorld = { it },
    val onAbandonUnservedTrackEdit: (PaxDemandWorld) -> PaxDemandWorld = { it },
)

/** Pure-value snapshot of world state read and transformed by [PassengerDemandEngine]. */
internal data class PaxDemandWorld(
    val now: GameTime = GameTime.ZERO,
    val stations: List<PaxDemandStation> = emptyList(),
    val lines: List<PaxDemandLine> = emptyList(),
    val passengers: List<StationPassengers> = emptyList(),
    val riders: List<PaxDemandTrainRiders> = emptyList(),
    val passengerRoutingMode: PaxJourneyRoutingMode = PaxJourneyRoutingMode.DIRECT,
    val passengerRouteBalances: List<PaxJourneyRouteBalance> = emptyList(),
    val passengerRouteMemo: PaxRouteCacheMemo<PaxRouteChoice> = PaxRouteCacheMemo(),
    val passengerPlan: PaxDemandPlanCache = PaxDemandPlanCache(),
    val serviceDay: PaxCrowdingDay = PaxCrowdingDay.STANDARD,
    val weeklyDemand: Boolean = false,
    val tidalDemand: Boolean = false,
    val drawsDemandFromLand: Boolean = false,
    val hasDemandEvents: Boolean = false,
    val hasDisruptions: Boolean = false,
    val hasTourism: Boolean = false,
    val hasCivicRiderBuildings: Boolean = false,
    val hasAirports: Boolean = false,
    val hasCoachStops: Boolean = false,
    val civicRiderBuildings: List<Long> = emptyList(),
    val airportStations: List<Long?> = emptyList(),
    val coachStations: List<Long?> = emptyList(),
    val expandedStationCapacities: Map<Long, Long> = emptyMap(),
    val acquisitions: List<PaxDemandAcquisition> = emptyList(),
    val townGrowthStations: List<Long> = emptyList(),
    val trackEditDepth: Int = 0,
    val planKeySupplier: ((PaxDemandWorld) -> PaxDemandPlanKey)? = null,
    val hooks: PaxDemandHooks = PaxDemandHooks(),
) {
    val hasPassengerExtraFlows: Boolean
        get() = hasTourism || civicRiderBuildings.isNotEmpty() || hasCivicRiderBuildings || hasAirports || hasCoachStops
}

/**
 * Pure-value rules of `Sources/GameCore/Passenger/PassengerDemand.swift`.
 */
internal object PassengerDemandEngine {
    /** A passenger's release is counted in 1/3600ths (iOS `GameWorld.releaseUnit`). */
    const val RELEASE_UNIT: Long = DemandRemainder.RELEASE_UNIT

    /** 04:00 cutoff when overnight waiting passengers go home (iOS `LineAcquisition.sameDayCutoff`). */
    const val SAME_DAY_CUTOFF: Long = 4L * 3_600L

    /** Suffix of `passengerProblem()`'s message for a group waiting for no trip (iOS `GameWorld.waitingForNoTrip`). */
    const val WAITING_FOR_NO_TRIP: String = "wait for a trip no line takes that way."

    /** Bounds for OD route balances checked by [passengerProblem]. */
    const val MAXIMUM_BALANCE_JOURNEYS: Int = 3
    const val MAXIMUM_BALANCE_WEIGHT: Long = 10_000L

    // region Day, weekend and trip scaling

    fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    /** The game day demand is worked out for, or `null` when every day is the same (iOS `GameWorld.demandDay`). */
    fun demandDay(world: PaxDemandWorld): Long? {
        val varies = world.weeklyDemand || world.hasDemandEvents || world.hasDisruptions ||
            world.hasTourism || world.hasCivicRiderBuildings || world.civicRiderBuildings.isNotEmpty() ||
            world.hasAirports || world.hasCoachStops
        return if (varies) dayIndex(world.now) else null
    }

    /** Whether today follows weekend hours: weekly demand on a weekend or holiday (iOS `GameWorld.isDemandWeekend`). */
    fun isDemandWeekend(world: PaxDemandWorld): Boolean {
        val day = dayIndex(world.now)
        return world.weeklyDemand && (StationDemandEngine.isWeekend(day) || world.hooks.holidayBoost(day) != null)
    }

    /** Today's starting trips for [demand] at [station] (iOS `GameWorld.trips(of:at:)`). */
    fun trips(world: PaxDemandWorld, demand: StationDemand, station: Long): Long {
        val base = if (world.weeklyDemand) demand.trips(dayIndex(world.now)) else demand.dailyTrips
        return scaledTrips(world, base, station)
    }

    /** [trips] at [station] scaled by local event, holiday, transit disruption and weather (iOS `GameWorld.scaledTrips`). */
    fun scaledTrips(world: PaxDemandWorld, trips: Long, station: Long, day: Long? = null): Long {
        if (!world.hasDemandEvents && !world.hasDisruptions) return trips
        val counted = day ?: dayIndex(world.now)
        val holidayBoost = world.hooks.holidayBoost(counted) ?: 0L
        val disruptionBoost = world.hooks.transitDisruptionDemandBoost(counted)
        val weatherDrop = world.hooks.weatherDrop(counted, station)
        val network = Math.multiplyExact(
            Math.addExact(Math.addExact(1_000L, holidayBoost), disruptionBoost),
            Math.subtractExact(1_000L, weatherDrop),
        ) / 1_000L
        val local = if (world.hasDemandEvents) world.hooks.demandMultiplier(station, counted) else 1_000L
        return Math.addExact(Math.multiplyExact(Math.multiplyExact(trips, local), network), 500_000L) / 1_000_000L
    }

    /** Attraction weights of [drawing] stations computed once for a plan (iOS `GameWorld.pulls(of:)`). */
    fun pulls(world: PaxDemandWorld, drawing: List<StationPassengers>): Map<Long, Long> =
        drawing.associate { entry -> entry.station to attraction(world, checkNotNull(entry.demand), entry.station) }

    /** How strongly [station] draws travellers today (iOS `GameWorld.attraction(of:at:)`). */
    fun attraction(world: PaxDemandWorld, demand: StationDemand, station: Long): Long =
        if (world.hasDemandEvents) {
            Math.multiplyExact(demand.dailyTrips, world.hooks.demandMultiplier(station, dayIndex(world.now)))
        } else {
            demand.dailyTrips
        }

    // endregion

    // region Commands

    fun setWeeklyDemand(world: PaxDemandWorld, enabled: Boolean): PaxDemandWorld {
        if (enabled == world.weeklyDemand) return world
        return world.copy(weeklyDemand = enabled, passengerPlan = PaxDemandPlanCache())
    }

    fun setTidalDemand(world: PaxDemandWorld, enabled: Boolean): PaxDemandWorld {
        if (enabled == world.tidalDemand) return world
        val updated = world.copy(tidalDemand = enabled, passengerPlan = PaxDemandPlanCache())
        return updated.hooks.refreshLandDemand(updated)
    }

    fun setPassengerRoutingMode(world: PaxDemandWorld, mode: PaxJourneyRoutingMode): PaxDemandWorld {
        if (mode == world.passengerRoutingMode) return world
        return world.copy(
            passengerRoutingMode = mode,
            passengerRouteBalances = emptyList(),
            passengerPlan = PaxDemandPlanCache(),
        )
    }

    /**
     * Sets or clears station [id]'s demand (iOS `GameWorld.setStationDemand(_:to:)`).
     * Checks errors in exact Swift order: unknownStation, invalidStationDemand, stationDemandFromLand.
     */
    fun setStationDemand(world: PaxDemandWorld, id: Long, demand: StationDemand?): GameErrorOutcome<PaxDemandWorld> {
        if (world.stations.none { it.id == id }) return GameErrorOutcome.Refused(GameError.UnknownStation(id))
        if (demand != null && !demand.isValid) return GameErrorOutcome.Refused(GameError.InvalidStationDemand)
        if (world.drawsDemandFromLand) return GameErrorOutcome.Refused(GameError.StationDemandFromLand)
        val updatedGrowth = world.townGrowthStations.filter { it != id }
        val updatedPassengers = world.passengers.toMutableList()
        val existingIndex = updatedPassengers.indexOfFirst { it.station == id }
        if (existingIndex >= 0) {
            val changed = updatedPassengers[existingIndex].with(demand = demand)
            if (changed.isEmpty) {
                updatedPassengers.removeAt(existingIndex)
            } else {
                updatedPassengers[existingIndex] = changed
            }
        } else if (demand != null) {
            val record = StationPassengers(id).with(demand = demand)
            val insertAt = updatedPassengers.indexOfFirst { it.station > id }.let { if (it < 0) updatedPassengers.size else it }
            updatedPassengers.add(insertAt, record)
        }
        return GameErrorOutcome.Done(
            world.copy(
                passengers = updatedPassengers,
                townGrowthStations = updatedGrowth,
                passengerPlan = PaxDemandPlanCache(),
            ),
        )
    }

    // endregion

    // region Basic queries & conservation ledger

    fun stationDemand(world: PaxDemandWorld, id: Long): StationDemand? =
        world.passengers.firstOrNull { it.station == id }?.demand

    fun waitingPassengers(world: PaxDemandWorld, id: Long): List<WaitingGroup> =
        world.passengers.firstOrNull { it.station == id }?.waiting ?: emptyList()

    fun passengerLedger(world: PaxDemandWorld, id: Long): PassengerLedger {
        val record = world.passengers.firstOrNull { it.station == id } ?: return PassengerLedger.EMPTY
        var waiting = 0L
        for (entry in world.passengers) {
            for (group in entry.waiting) {
                if ((group.journey?.origin ?: entry.station) == id) {
                    waiting = Math.addExact(waiting, group.count)
                }
            }
        }
        var riding = 0L
        for (entry in world.riders) {
            for (group in entry.groups) {
                if (group.origin == id) {
                    riding = Math.addExact(riding, group.count)
                }
            }
        }
        return record.ledger(waiting = waiting, riding = riding)
    }

    /** The direct same-line trip from [origin] to [destination] on [line], or `null` (iOS `GameWorld.trip(on:from:to:)`). */
    fun trip(line: PaxDemandLine, origin: Long, destination: Long): PassengerTrip? {
        if (origin == destination) return null
        val from = line.stops.indexOf(origin)
        if (from < 0) return null
        val to = line.stops.indexOf(destination)
        if (to < 0) return null
        if (!line.runsServe(from, to)) return null
        return PassengerTrip(
            line = line.id,
            direction = if (to > from) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND,
        )
    }

    /** Lowest-numbered non-freight line carrying a direct trip from [origin] to [destination] (iOS `GameWorld.passengerTrip`). */
    fun passengerTrip(world: PaxDemandWorld, origin: Long, destination: Long): PassengerTrip? {
        if (origin == destination) return null
        for (line in world.lines) {
            if (line.isFreight) continue
            val found = trip(line, origin, destination)
            if (found != null) return found
        }
        return null
    }

    fun allowsService(world: PaxDemandWorld, id: Long): Boolean =
        world.stations.firstOrNull { it.id == id }?.operationMode?.allowsService ?: false

    fun allowsEntry(world: PaxDemandWorld, id: Long): Boolean =
        world.stations.firstOrNull { it.id == id }?.operationMode?.allowsEntry ?: false

    // endregion

    // region Daily and hourly demand

    fun dailyDemandContext(world: PaxDemandWorld, shouldContinue: () -> Boolean = { true }): PaxDemandDailyContext? {
        var stopped = false
        fun keepsGoing(): Boolean {
            if (stopped) return false
            if (!shouldContinue()) {
                stopped = true
                return false
            }
            return true
        }
        if (!keepsGoing()) return null
        val network = world.passengerRoutingMode == PaxJourneyRoutingMode.NETWORK
        val graph = if (network) world.hooks.buildRouteGraph?.invoke() else null
        if (!keepsGoing()) return null
        val precomputedMemo = if (graph != null && world.passengerRouteMemo.graph == graph) world.passengerRouteMemo else null
        val tourists = currentTouristFlows(world, graph, precomputedMemo, ::keepsGoing)
        if (!keepsGoing()) return null
        val typhoons = world.hooks.typhoonMultipliers()
        if (!keepsGoing()) return null
        val rivals = if (network) world.hooks.coachRivals() else emptyMap()
        if (!keepsGoing()) return null
        val classKeeps = world.hooks.fareClassKeeps()
        if (!keepsGoing()) return null
        val serviceStations = world.stations.filter { it.operationMode.allowsService }.mapTo(HashSet()) { it.id }
        if (!keepsGoing()) return null
        val attractions = HashMap<Long, Long>(world.passengers.size)
        for (record in world.passengers) {
            if (!keepsGoing()) return null
            val demand = record.demand
            if (demand != null && demand.dailyTrips > 0L) {
                attractions[record.station] = attraction(world, demand, record.station)
            }
        }
        return PaxDemandDailyContext(
            network = network,
            graph = graph,
            precomputedMemo = precomputedMemo,
            tourists = tourists,
            typhoons = typhoons,
            rivals = rivals,
            classKeeps = classKeeps,
            serviceStations = serviceStations,
            attractions = attractions,
            timedEvents = world.hooks.timedDemandEvents(dayIndex(world.now)),
            isWeekend = isDemandWeekend(world),
        )
    }

    fun dailyDemand(
        world: PaxDemandWorld,
        origin: Long,
        destination: Long,
        context: PaxDemandDailyContext? = null,
        shouldContinue: () -> Boolean = { true },
    ): Long? {
        val details = dailyDemandDetailsOrNil(world, origin, context, onlyDestination = destination, shouldContinue = shouldContinue)
            ?: return null
        return details.firstOrNull { it.destination == destination }?.trips ?: 0L
    }

    fun dailyDemands(
        world: PaxDemandWorld,
        origin: Long,
        context: PaxDemandDailyContext? = null,
        shouldContinue: () -> Boolean = { true },
    ): Map<Long, Long>? {
        val details = dailyDemandDetailsOrNil(world, origin, context, onlyDestination = null, shouldContinue = shouldContinue)
            ?: return null
        val result = LinkedHashMap<Long, Long>()
        for (entry in details) {
            if (entry.trips > 0L) result[entry.destination] = entry.trips
        }
        return result
    }

    fun dailyDemandDetails(
        world: PaxDemandWorld,
        origin: Long,
        context: PaxDemandDailyContext? = null,
        onlyDestination: Long? = null,
        shouldContinue: () -> Boolean = { true },
    ): List<PaxDemandDetail> = dailyDemandDetailsOrNil(world, origin, context, onlyDestination, shouldContinue).orEmpty()

    fun dailyDemandDetailsOrNil(
        world: PaxDemandWorld,
        origin: Long,
        context: PaxDemandDailyContext? = null,
        onlyDestination: Long? = null,
        shouldContinue: () -> Boolean = { true },
    ): List<PaxDemandDetail>? {
        var stopped = false
        fun keepsGoing(): Boolean {
            if (stopped) return false
            if (!shouldContinue()) {
                stopped = true
                return false
            }
            return true
        }
        if (!keepsGoing()) return null
        val demand = stationDemand(world, origin) ?: return emptyList()
        if (!allowsEntry(world, origin)) return emptyList()
        val network = context?.network ?: (world.passengerRoutingMode == PaxJourneyRoutingMode.NETWORK)
        var graph = context?.graph
        val precomputedMemo = context?.precomputedMemo
        val tourists: Map<Long, TouristFlows.Pair> = when {
            context != null -> context.tourists.pairs[origin].orEmpty()
            world.hasPassengerExtraFlows -> {
                if (network && graph == null) {
                    if (!keepsGoing()) return null
                    graph = world.hooks.buildRouteGraph?.invoke()
                }
                val computed = currentTouristFlows(world, graph, precomputedMemo = null, shouldContinue = ::keepsGoing)
                if (stopped) return null
                computed.pairs[origin].orEmpty()
            }
            else -> emptyMap()
        }
        if (demand.dailyTrips <= 0L && !(network && demand.hinterland > 0L) && tourists.isEmpty()) return emptyList()
        if (onlyDestination != null) {
            if (origin == onlyDestination) return emptyList()
            val targetDemand = stationDemand(world, onlyDestination) ?: return emptyList()
            val targetEligible = targetDemand.dailyTrips > 0L || (network && targetDemand.hinterland > 0L) || tourists[onlyDestination] != null
            val targetServed = context?.serviceStations?.contains(onlyDestination) ?: allowsService(world, onlyDestination)
            if (!targetEligible || !targetServed) return emptyList()
        }
        if (network && graph == null) {
            if (!keepsGoing()) return null
            graph = world.hooks.buildRouteGraph?.invoke()
        }
        val stationIds = world.stations.mapTo(HashSet()) { it.id }
        val searches = graph?.let(::PaxRouteSearches)
        val highSpeedLines = world.lines.filter { it.isHighSpeed }.mapTo(HashSet()) { it.id }

        fun eligibleDestination(record: StationPassengers): Pair<StationDemand, Long>? {
            val recordDemand = record.demand ?: return null
            val hasFlow = recordDemand.dailyTrips > 0L || (network && recordDemand.hinterland > 0L) || tourists[record.station] != null
            if (!hasFlow) return null
            val served = context?.serviceStations?.contains(record.station) ?: allowsService(world, record.station)
            if (!served) return null
            val weight = if (recordDemand.dailyTrips > 0L) {
                context?.attractions?.get(record.station) ?: attraction(world, recordDemand, record.station)
            } else {
                0L
            }
            return recordDemand to weight
        }

        fun routeInfo(destination: Long): Pair<PassengerTrip, PaxRoute?>? {
            return if (network) {
                val pair = PaxRouteCachePair(origin = origin, destination = destination)
                val choices = precomputedMemo?.get(pair)
                    ?: PassengerRoutesEngine.passengerRouteChoices(stationIds, origin, destination, checkNotNull(searches))
                val leg = choices.firstOrNull()?.route?.legs?.firstOrNull()?.ride ?: return null
                val fastest = choices.minByOrNull { it.route.totalMinutes }?.route
                PassengerTrip(line = leg.line, direction = leg.direction) to fastest
            } else {
                passengerTrip(world, origin, destination)?.let { it to null }
            }
        }

        fun makeDetail(
            destination: Long,
            destinationDemand: StationDemand,
            trip: PassengerTrip,
            share: Long,
            route: PaxRoute?,
            typhoons: Map<Long, Long>,
            rivals: Map<Long, Map<Long, PaxDemandCoachRival>>,
            classKeeps: Map<Long, Long>,
        ): PaxDemandDetail {
            val afterTyphoon = DistanceDemandEngine.typhoonTrips(share, origin, destination, typhoons)
            val left = world.hooks.distancedTrips(afterTyphoon, origin, destination)
            val fared = faredTrips(left, world.hooks.fareDemandFactor(origin, destination))
            var trips = fareClassKept(fared, trip.line, classKeeps)
            val tooExpensive = Math.subtractExact(left, trips)
            var switched = 0L
            var byCoach = 0L
            var between = if (network) {
                fareClassKept(
                    world.hooks.intercityTrips(origin, demand, destination, destinationDemand, typhoons),
                    trip.line,
                    classKeeps,
                )
            } else {
                0L
            }
            if (route != null) {
                val minutes = route.totalMinutes
                val decayed = PassengerCrowdingEngine.decayed(trips, minutes)
                trips = world.hooks.modeShiftKept(decayed, origin, destination, minutes)
                switched = Math.subtractExact(decayed, trips)
                between = PassengerCrowdingEngine.decayed(between, minutes)
                val rival = rivals[origin]?.get(destination)
                if (rival != null) {
                    val before = Math.addExact(trips, between)
                    val fast = route.legs.any { it.ride.line in highSpeedLines }
                    trips = world.hooks.coachKept(trips, origin, destination, minutes, fast, rival)
                    between = world.hooks.coachKept(between, origin, destination, minutes, fast, rival)
                    byCoach = Math.subtractExact(Math.subtractExact(before, trips), between)
                }
            }
            val extra = tourists[destination]?.total ?: 0L
            return PaxDemandDetail(
                destination = destination,
                trips = Math.addExact(Math.addExact(trips, between), extra),
                trip = trip,
                tooExpensive = tooExpensive,
                switched = switched,
                byCoach = byCoach,
                route = route,
            )
        }

        val originTrips = trips(world, demand, origin)
        if (onlyDestination != null) {
            if (!keepsGoing()) return null
            val targetRoute = routeInfo(onlyDestination) ?: return emptyList()
            val targetDemand = checkNotNull(stationDemand(world, onlyDestination))
            val share = if (originTrips == 0L) {
                0L
            } else {
                val reached = ArrayList<Pair<Long, Long>>()
                var targetIndex: Int? = null
                for (record in world.passengers) {
                    if (!keepsGoing()) return null
                    val eligible = eligibleDestination(record) ?: continue
                    if (record.station == onlyDestination) {
                        targetIndex = reached.size
                        reached.add(record.station to eligible.second)
                    } else {
                        val isReached = if (network) {
                            val pair = PaxRouteCachePair(origin = origin, destination = record.station)
                            val cached = precomputedMemo?.get(pair)
                            if (cached != null) {
                                cached.firstOrNull()?.route?.legs?.firstOrNull() != null
                            } else {
                                PassengerRoutesEngine.hasPassengerRouteChoice(stationIds, origin, record.station, checkNotNull(searches))
                            }
                        } else {
                            passengerTrip(world, origin, record.station) != null
                        }
                        if (!isReached) continue
                        reached.add(record.station to eligible.second)
                    }
                }
                if (!keepsGoing()) return null
                val foundIndex = targetIndex ?: return emptyList()
                val weights = reached.map { (dest, weight) -> world.hooks.farWeight(weight, origin, dest) }
                apportion(originTrips, weights)[foundIndex]
            }
            val typhoons = context?.typhoons ?: world.hooks.typhoonMultipliers()
            val rivals = context?.rivals ?: if (network) world.hooks.coachRivals() else emptyMap()
            val classKeeps = context?.classKeeps ?: world.hooks.fareClassKeeps()
            return listOf(
                makeDetail(
                    destination = onlyDestination,
                    destinationDemand = targetDemand,
                    trip = targetRoute.first,
                    share = share,
                    route = targetRoute.second,
                    typhoons = typhoons,
                    rivals = rivals,
                    classKeeps = classKeeps,
                ),
            )
        }

        val reached = ArrayList<Triple<Long, Long, PassengerTrip>>()
        val fastestMap = HashMap<Long, PaxRoute>()
        val destinations = HashMap<Long, StationDemand>()
        for (record in world.passengers) {
            if (!keepsGoing()) return null
            val eligible = eligibleDestination(record) ?: continue
            destinations[record.station] = eligible.first
            val info = routeInfo(record.station) ?: continue
            info.second?.let { fastestMap[record.station] = it }
            reached.add(Triple(record.station, eligible.second, info.first))
        }
        if (!keepsGoing()) return null
        val weights = reached.map { (dest, weight, _) -> world.hooks.farWeight(weight, origin, dest) }
        val shares = apportion(originTrips, weights)
        val typhoons = context?.typhoons ?: world.hooks.typhoonMultipliers()
        val rivals = context?.rivals ?: if (network) world.hooks.coachRivals() else emptyMap()
        val classKeeps = context?.classKeeps ?: world.hooks.fareClassKeeps()
        return reached.zip(shares) { (dest, _, trip), share ->
            makeDetail(
                destination = dest,
                destinationDemand = destinations.getValue(dest),
                trip = trip,
                share = share,
                route = fastestMap[dest],
                typhoons = typhoons,
                rivals = rivals,
                classKeeps = classKeeps,
            )
        }
    }

    fun hourlyDemand(world: PaxDemandWorld, origin: Long, destination: Long): List<Long> =
        hourlyDemand(world, dailyDemand(world, origin, destination) ?: 0L, origin, destination)

    fun hourlyDemand(
        world: PaxDemandWorld,
        trips: Long,
        origin: Long,
        destination: Long,
        context: PaxDemandDailyContext? = null,
    ): List<Long> {
        if (trips <= 0L) return List(24) { 0L }
        val from = stationDemand(world, origin) ?: return List(24) { 0L }
        val to = stationDemand(world, destination) ?: return List(24) { 0L }
        val tourists = context?.tourists ?: currentTouristFlows(world)
        val extra = tourists.trips(origin, destination)
        val timed = context?.timedEvents ?: world.hooks.timedDemandEvents(dayIndex(world.now))
        val weekend = context?.isWeekend ?: isDemandWeekend(world)
        if (extra <= 0L) {
            return eventHourly(trips, origin, from, destination, to, weekend, world.tidalDemand, timed)
        }
        val ordinary = eventHourly(maxOf(0L, trips - extra), origin, from, destination, to, weekend, world.tidalDemand, timed)
        val touristHours = tourists.hourly(origin, destination)
        return List(24) { h -> Math.addExact(ordinary[h], touristHours[h]) }
    }

    /** [trips] scaled by fare elasticity [factor] in thousandths, rounded half up (iOS `GameWorld.faredTrips`). */
    fun faredTrips(trips: Long, factor: Long?): Long {
        if (trips <= 0L || factor == null) return trips
        return Math.addExact(Math.multiplyExact(trips, factor), 500L) / 1_000L
    }

    /** [trips] scaled by line's fare-class keep in thousandths, rounded half up (iOS `GameWorld.fareClassKept`). */
    fun fareClassKept(trips: Long, line: Long, keeps: Map<Long, Long>): Long {
        if (trips <= 0L) return trips
        val keep = keeps[line] ?: return trips
        return Math.addExact(Math.multiplyExact(trips, keep), 500L) / 1_000L
    }

    /** [trips] shared among 24 hours by kind (iOS `GameWorld.hourly(_:from:to:weekend:)`). */
    fun hourly(
        trips: Long,
        originKind: SubsidiaryDemandKind,
        destinationKind: SubsidiaryDemandKind,
        weekend: Boolean = false,
    ): List<Long> = hourly(
        trips = trips,
        origin = StationDemand(kind = originKind, dailyTrips = 0L),
        destination = StationDemand(kind = destinationKind, dailyTrips = 0L),
        weekend = weekend,
        tidal = false,
    )

    /** [trips] shared among 24 hours by station demand, weekend and tidal flags (iOS `GameWorld.hourly`). */
    fun hourly(
        trips: Long,
        origin: StationDemand,
        destination: StationDemand,
        weekend: Boolean = false,
        tidal: Boolean = false,
    ): List<Long> {
        val tide = tidal && !weekend
        val departures = origin.departureShape(tidal = tide)
        val arrivals = destination.arrivalShape(tidal = tide)
        val day = when {
            !tidal && !weekend -> StationDemandEngine.DAY_SHAPE
            !tidal && weekend -> StationDemandEngine.WEEKEND_SHAPE
            tidal && !weekend -> StationDemandEngine.TIDAL_DAY_SHAPE
            else -> StationDemandEngine.TIDAL_WEEKEND_SHAPE
        }
        val weights = (0..<24).map { h ->
            Math.multiplyExact(Math.multiplyExact(day[h], departures[h]), arrivals[h])
        }
        return apportion(trips, weights)
    }

    /**
     * [trips] shared among 24 hours, pulling timed demand-event waves into
     * closing+30 / opening-30 bursts (iOS `GameWorld.eventHourly`, decision 730).
     */
    fun eventHourly(
        trips: Long,
        origin: Long,
        from: StationDemand,
        destination: Long,
        to: StationDemand,
        weekend: Boolean,
        tidal: Boolean,
        timed: Map<Long, DemandEvent>,
    ): List<Long> {
        var rest = trips
        val waves = ArrayList<Pair<Long, Long>>(2)
        timed[origin]?.closes?.let { closes ->
            val event = timed.getValue(origin)
            val wave = eventShare(rest, event.boost)
            waves.add(wave to Math.addExact(closes, 30L))
            rest = Math.subtractExact(rest, wave)
        }
        timed[destination]?.opens?.let { opens ->
            val event = timed.getValue(destination)
            val wave = eventShare(rest, event.boost)
            waves.add(wave to Math.subtractExact(opens, 30L))
            rest = Math.subtractExact(rest, wave)
        }
        val hours = hourly(rest, origin = from, destination = to, weekend = weekend, tidal = tidal).toLongArray()
        val offset = if (tidal) 30L else 0L
        for ((waveTrips, minute) in waves) {
            if (waveTrips <= 0L) continue
            val centre = Math.subtractExact(minute, offset)
            val hour = (centre / 60L).toInt()
            if (centre % 60L == 0L) {
                hours[hour] = Math.addExact(hours[hour], waveTrips)
            } else {
                val secondHalf = waveTrips / 2L
                hours[hour] = Math.addExact(hours[hour], Math.subtractExact(waveTrips, secondHalf))
                hours[hour + 1] = Math.addExact(hours[hour + 1], secondHalf)
            }
        }
        return hours.toList()
    }

    /** Part of [trips] brought by an event of [boost] thousandths (iOS `GameWorld.eventShare(of:boost:)`). */
    fun eventShare(trips: Long, boost: Long): Long {
        val multiplier = Math.addExact(1_000L, boost)
        val base = Math.addExact(Math.multiplyExact(trips, 1_000L), multiplier / 2L) / multiplier
        return Math.subtractExact(trips, base)
    }

    /** Largest-remainder apportionment, ties to earlier index (iOS `GameWorld.apportion(_:by:)`). */
    fun apportion(total: Long, weights: List<Long>): List<Long> = CivicRidersEngine.apportion(total, weights)

    // endregion

    // region Service validity & abandonment

    fun isServed(
        world: PaxDemandWorld,
        group: WaitingGroup,
        station: Long,
        checkingLeg: ((PaxJourneyLeg) -> Boolean)? = null,
        onFreightLines: Boolean = false,
    ): Boolean {
        val line = world.lines.firstOrNull { it.id == group.line } ?: return false
        if (!onFreightLines && line.isFreight) return false
        val journey = group.journey
        if (journey != null) {
            if (journey.leg.from != station ||
                journey.leg.line != group.line ||
                journey.leg.direction != group.direction ||
                journey.leg.to != group.destination
            ) {
                return false
            }
            val pending = journey.legs.drop(journey.current)
            val check = checkingLeg ?: { leg -> isServed(world, leg, onFreightLines = onFreightLines) }
            if (!pending.all(check)) return false
            val stationPoints = world.stations.associate { it.id to it.point }
            return pending.zipWithNext().all { (prev, next) ->
                PassengerRoutesEngine.connects(stationPoints, prev, next, world.hooks.areLinkedForTransfer)
            }
        }
        if (!allowsService(world, station) || !allowsService(world, group.destination)) return false
        return trip(line, station, group.destination) == group.trip
    }

    fun isServed(world: PaxDemandWorld, leg: PaxJourneyLeg, memo: PaxDemandDispatchMemo): Boolean {
        val key = PaxDemandScheduledService(line = leg.line, pattern = leg.pattern)
        val runs = memo.scheduledServices[key] ?: isScheduled(world, leg.line, leg.pattern).also {
            memo.scheduledServices[key] = it
        }
        return isServed(world, leg, scheduled = runs, onFreightLines = false)
    }

    fun isServed(world: PaxDemandWorld, leg: PaxJourneyLeg, onFreightLines: Boolean = false): Boolean =
        isServed(world, leg, scheduled = isScheduled(world, leg.line, leg.pattern), onFreightLines = onFreightLines)

    fun isScheduled(world: PaxDemandWorld, lineId: Long, pattern: Long?): Boolean {
        val line = world.lines.firstOrNull { it.id == lineId } ?: return false
        val service = line.serviceIndex(pattern) ?: return false
        if (!line.hasJourneyForService(service)) return false
        return scheduledLevels(line.window, world.serviceDay).any { level -> line.serviceHeadway(service, level) != null }
    }

    private fun isServed(
        world: PaxDemandWorld,
        leg: PaxJourneyLeg,
        scheduled: Boolean,
        onFreightLines: Boolean,
    ): Boolean {
        if (!allowsService(world, leg.from) || !allowsService(world, leg.to)) return false
        val line = world.lines.firstOrNull { it.id == leg.line } ?: return false
        if ((!onFreightLines && line.isFreight) || !scheduled) return false
        if (line.isRing && line.hasRuns) {
            if (leg.pattern != null) return false
            val from = line.stops.indexOf(leg.from)
            val to = line.stops.indexOf(leg.to)
            if (from < 0 || to < 0) return false
            val way = if (leg.direction == PaxJourneyDirection.OUTBOUND) PaxRouteRingDirection.INNER else PaxRouteRingDirection.OUTER
            return line.runsServeRing(from, to, way)
        }
        if (line.isRing) {
            val direction = if (leg.direction == PaxJourneyDirection.OUTBOUND) PaxRouteRingDirection.INNER else PaxRouteRingDirection.OUTER
            if (!line.ringWayRuns(direction)) return false
            val hasLap = if (direction == PaxRouteRingDirection.INNER) line.hasJourneyForService(0) else line.hasOuterRingJourney()
            if (!hasLap) return false
            val calls = line.ringCalls(direction).map { line.stops[it] }
            return calls.indices.any { idx ->
                calls[idx] == leg.from && (idx + 1..calls.lastIndex).any { calls[it] == leg.to }
            }
        }
        if (line.hasRuns) {
            if (leg.pattern != null) return false
            val from = line.stops.indexOf(leg.from)
            val to = line.stops.indexOf(leg.to)
            if (from < 0 || to < 0) return false
            if ((from < to) != (leg.direction == PaxJourneyDirection.OUTBOUND)) return false
            return line.runsServe(from, to)
        }
        val service = line.serviceIndex(leg.pattern) ?: return false
        val calls = line.callsOfService(service).map { line.stops[it] }
        val ordered = if (leg.direction == PaxJourneyDirection.OUTBOUND) calls else calls.asReversed()
        return ordered.indices.any { idx ->
            ordered[idx] == leg.from && (idx + 1..ordered.lastIndex).any { ordered[it] == leg.to }
        }
    }

    fun scheduledLevels(window: PaxCrowdingWindow, serviceDay: PaxCrowdingDay): List<ServiceLevelKind> {
        val levels = ArrayList<ServiceLevelKind>()
        for (band in serviceDay.bands) {
            if (window.contains(band.start)) levels.add(band.level)
        }
        if (window is PaxCrowdingWindow.Hours) {
            levels.add(serviceDay.level(window.open))
        }
        return levels
    }

    /** Everyone waiting at [waitingAt] leaves, credited as abandoned at their origin (iOS `abandonPassengers(waitingAt:)`). */
    fun abandonPassengers(world: PaxDemandWorld, waitingAt: Long): PaxDemandWorld {
        val index = world.passengers.indexOfFirst { it.station == waitingAt }
        if (index < 0) return world
        val updated = world.passengers.toMutableList()
        val departure = updated[index].abandonGroups { false }
        updated[index] = departure.record
        val abandoned = HashMap<Long, Long>()
        for (group in departure.left) {
            val origin = group.journey?.origin ?: waitingAt
            abandoned[origin] = Math.addExact(abandoned[origin] ?: 0L, group.count)
        }
        for (origin in abandoned.keys.sorted()) {
            val recordIdx = updated.indexOfFirst { it.station == origin }
            if (recordIdx >= 0) {
                updated[recordIdx] = updated[recordIdx].with(
                    abandoned = Math.addExact(updated[recordIdx].abandoned, abandoned.getValue(origin)),
                )
            }
        }
        updated.removeAll { it.isEmpty }
        return world.copy(passengers = updated)
    }

    /** At 04:00 ([SAME_DAY_CUTOFF]), sends everyone still waiting home (iOS `sendWaitingPassengersHome(at:)`). */
    fun sendWaitingPassengersHome(world: PaxDemandWorld, now: GameTime): PaxDemandWorld {
        val day = GameTime.SECONDS_PER_DAY
        val secondOfDay = (now.seconds % day + day) % day
        if (secondOfDay != SAME_DAY_CUTOFF) return world
        val updated = world.passengers.toMutableList()
        val abandoned = HashMap<Long, Long>()
        for (index in updated.indices) {
            if (updated[index].waiting.isEmpty()) continue
            val station = updated[index].station
            val departure = updated[index].abandonGroups { false }
            updated[index] = departure.record
            for (group in departure.left) {
                val origin = group.journey?.origin ?: station
                abandoned[origin] = Math.addExact(abandoned[origin] ?: 0L, group.count)
            }
        }
        if (abandoned.isEmpty()) return world
        for (origin in abandoned.keys.sorted()) {
            val recordIdx = updated.indexOfFirst { it.station == origin }
            if (recordIdx >= 0) {
                updated[recordIdx] = updated[recordIdx].with(
                    abandoned = Math.addExact(updated[recordIdx].abandoned, abandoned.getValue(origin)),
                )
            }
        }
        updated.removeAll { it.isEmpty }
        return world.copy(passengers = updated)
    }

    /** Groups multiple edits into one passenger abandonment pass, atomic on error (iOS `editTrackAsOne`). */
    fun <R> editTrackAsOne(
        world: PaxDemandWorld,
        edit: (PaxDemandWorld) -> GameErrorOutcome<Pair<PaxDemandWorld, R>>,
    ): GameErrorOutcome<Pair<PaxDemandWorld, R>> {
        val entered = world.copy(trackEditDepth = world.trackEditDepth + 1)
        return when (val outcome = edit(entered)) {
            is GameErrorOutcome.Refused -> outcome
            is GameErrorOutcome.Done -> {
                val (edited, result) = outcome.value
                val exited = edited.copy(trackEditDepth = edited.trackEditDepth - 1)
                GameErrorOutcome.Done(abandonUnservedPassengers(exited) to result)
            }
        }
    }

    /** Abandons waiting groups and unconnectable route balances after a network edit (iOS `abandonUnservedPassengers`). */
    fun abandonUnservedPassengers(world: PaxDemandWorld): PaxDemandWorld {
        if (world.trackEditDepth != 0) return world
        val afterHooks = world.hooks.onAbandonUnservedTrackEdit(world).copy(passengerPlan = PaxDemandPlanCache())
        val stationPoints = afterHooks.stations.associate { it.id to it.point }
        val keptBalances = afterHooks.passengerRouteBalances.filter { balance ->
            balance.journeys.all { journey ->
                journey.legs.zipWithNext().all { (prev, next) ->
                    PassengerRoutesEngine.connects(stationPoints, prev, next, afterHooks.hooks.areLinkedForTransfer)
                }
            }
        }
        val valid = servedWaitingLegs(afterHooks, onFreightLines = false)
        val updated = afterHooks.passengers.toMutableList()
        val abandoned = HashMap<Long, Long>()
        for (index in updated.indices) {
            val station = updated[index].station
            val departure = updated[index].abandonGroups { group ->
                isServed(afterHooks, group, station, checkingLeg = { it in valid }, onFreightLines = false)
            }
            updated[index] = departure.record
            for (group in departure.left) {
                val origin = group.journey?.origin ?: station
                abandoned[origin] = Math.addExact(abandoned[origin] ?: 0L, group.count)
            }
        }
        for (origin in abandoned.keys.sorted()) {
            val recordIdx = updated.indexOfFirst { it.station == origin }
            if (recordIdx >= 0) {
                updated[recordIdx] = updated[recordIdx].with(
                    abandoned = Math.addExact(updated[recordIdx].abandoned, abandoned.getValue(origin)),
                )
            }
        }
        updated.removeAll { it.isEmpty }
        return afterHooks.copy(passengers = updated, passengerRouteBalances = keptBalances)
    }

    /** Decision 1101: abandons waiting groups waiting only for a missing run on save load (iOS `sendAwayPassengersWaitingForNoTrip`). */
    fun sendAwayPassengersWaitingForNoTrip(world: PaxDemandWorld): PaxDemandWorld {
        val valid = servedWaitingLegs(world, onFreightLines = true)
        val stationIds = world.stations.mapTo(HashSet()) { it.id }
        val originStations = world.passengers.mapTo(HashSet()) { it.station }
        val updated = world.passengers.toMutableList()
        val abandoned = HashMap<Long, Long>()
        for (index in updated.indices) {
            val station = updated[index].station
            if (station !in stationIds) continue
            val departure = updated[index].abandonGroups { group ->
                val origin = group.journey?.origin ?: station
                origin !in originStations ||
                    !waitsForAMissingRun(world, group, station) ||
                    isServed(world, group, station, checkingLeg = { it in valid }, onFreightLines = true)
            }
            updated[index] = departure.record
            for (group in departure.left) {
                val origin = group.journey?.origin ?: station
                abandoned[origin] = Math.addExact(abandoned[origin] ?: 0L, group.count)
            }
        }
        for (origin in abandoned.keys.sorted()) {
            val recordIdx = updated.indexOfFirst { it.station == origin }
            if (recordIdx >= 0) {
                updated[recordIdx] = updated[recordIdx].with(
                    abandoned = Math.addExact(updated[recordIdx].abandoned, abandoned.getValue(origin)),
                )
            }
        }
        // Decision 2194: a record with nothing left in it is not kept, as a save refuses it.
        updated.removeAll { it.isEmpty }
        return world.copy(passengers = updated)
    }

    /** Whether [group] at [station] has a remaining leg on a non-ring line with runs whose runs skip it (iOS `waitsForAMissingRun`). */
    fun waitsForAMissingRun(world: PaxDemandWorld, group: WaitingGroup, station: Long): Boolean {
        fun missingRun(lineId: Long, direction: PaxJourneyDirection, from: Long, to: Long): Boolean {
            val line = world.lines.firstOrNull { it.id == lineId } ?: return false
            if (!line.hasRuns || line.isRing) return false
            val start = line.stops.indexOf(from)
            val end = line.stops.indexOf(to)
            if (start < 0 || end < 0 || start == end) return false
            if ((end > start) != (direction == PaxJourneyDirection.OUTBOUND)) return false
            return !line.runsServe(start, end)
        }
        val journey = group.journey ?: return missingRun(group.line, group.direction, station, group.destination)
        if (journey.leg.from != station ||
            journey.leg.line != group.line ||
            journey.leg.direction != group.direction ||
            journey.leg.to != group.destination
        ) {
            return false
        }
        return journey.legs.drop(journey.current).any { leg -> missingRun(leg.line, leg.direction, leg.from, leg.to) }
    }

    /** Validates every distinct remaining planned leg across all waiting groups (iOS `servedWaitingLegs`). */
    fun servedWaitingLegs(world: PaxDemandWorld, onFreightLines: Boolean = false): Set<PaxJourneyLeg> {
        val pending = LinkedHashSet<PaxJourneyLeg>()
        for (record in world.passengers) {
            for (group in record.waiting) {
                val journey = group.journey ?: continue
                for (i in journey.current..<journey.legs.size) pending.add(journey.legs[i])
            }
        }
        val scheduled = HashMap<PaxDemandScheduledService, Boolean>()
        val result = HashSet<PaxJourneyLeg>()
        for (leg in pending) {
            val key = PaxDemandScheduledService(line = leg.line, pattern = leg.pattern)
            val runs = scheduled[key] ?: isScheduled(world, leg.line, leg.pattern).also { scheduled[key] = it }
            if (isServed(world, leg, scheduled = runs, onFreightLines = onFreightLines)) {
                result.add(leg)
            }
        }
        return result
    }

    /** Reindexes waiting and riding journeys after removing [removingPattern] of [line] (iOS `reindexPassengerJourneys`). */
    fun reindexPassengerJourneys(world: PaxDemandWorld, line: Long, removingPattern: Long): PaxDemandWorld {
        val updatedPassengers = world.passengers.toMutableList()
        val abandoned = HashMap<Long, Long>()
        for (index in updatedPassengers.indices) {
            val departure = updatedPassengers[index].reindexJourneys(line, removingPattern)
            updatedPassengers[index] = departure.record
            for (group in departure.left) {
                val origin = checkNotNull(group.journey).origin
                abandoned[origin] = Math.addExact(abandoned[origin] ?: 0L, group.count)
            }
        }
        val updatedRiders = world.riders.mapNotNull { entry ->
            val keptGroups = entry.groups.mapNotNull { group ->
                val journey = group.journey ?: return@mapNotNull group
                val updatedJourney = journey.reindexed(line, removingPattern, riding = true)
                if (updatedJourney == null) {
                    abandoned[group.origin] = Math.addExact(abandoned[group.origin] ?: 0L, group.count)
                    null
                } else {
                    group.copy(journey = updatedJourney)
                }
            }
            if (keptGroups.isEmpty()) null else entry.copy(groups = keptGroups)
        }
        for (origin in abandoned.keys.sorted()) {
            val idx = updatedPassengers.indexOfFirst { it.station == origin }
            updatedPassengers[idx] = updatedPassengers[idx].with(
                abandoned = Math.addExact(updatedPassengers[idx].abandoned, abandoned.getValue(origin)),
            )
        }
        val updatedBalances = world.passengerRouteBalances.filter { balance ->
            balance.journeys.none { journey ->
                journey.legs.any { it.line == line && (it.pattern ?: -1L) >= removingPattern }
            }
        }
        // Decision 2194: a record with nothing left in it is not kept, as a save refuses it.
        updatedPassengers.removeAll { it.isEmpty }
        return world.copy(
            passengers = updatedPassengers,
            riders = updatedRiders,
            passengerRouteBalances = updatedBalances,
        )
    }

    // endregion

    // region Plan compilation, minute release and remainders

    fun makePassengerPlan(world: PaxDemandWorld): PaxDemandPlan? =
        makePassengerPlan(world, PaxRouteCacheMemo()).first

    fun makePassengerPlan(
        world: PaxDemandWorld,
        memo: PaxRouteCacheMemo<PaxRouteChoice>,
    ): Pair<PaxDemandPlan?, PaxRouteCacheMemo<PaxRouteChoice>> {
        if (world.passengerRoutingMode == PaxJourneyRoutingMode.NETWORK) {
            return makeNetworkPassengerPlan(world, memo)
        }
        val weekend = isDemandWeekend(world)
        val firstCalls = world.lines.map { line ->
            val calls = HashMap<Long, Int>()
            if (!line.isFreight) {
                line.stops.forEachIndexed { index, stop ->
                    if (stop !in calls) calls[stop] = index
                }
            }
            calls
        }
        fun directTrip(origin: Long, destination: Long): PassengerTrip? {
            if (origin == destination) return null
            for (index in firstCalls.indices) {
                val calls = firstCalls[index]
                val from = calls[origin] ?: continue
                val to = calls[destination] ?: continue
                if (world.lines[index].runsServe(from, to)) {
                    return PassengerTrip(
                        line = world.lines[index].id,
                        direction = if (to > from) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND,
                    )
                }
            }
            return null
        }
        val drawing = world.passengers.filter { (it.demand?.dailyTrips ?: 0L) > 0L && allowsService(world, it.station) }
        val pull = pulls(world, drawing)
        val typhoons = world.hooks.typhoonMultipliers()
        val timed = world.hooks.timedDemandEvents(dayIndex(world.now))
        val tourists = world.hooks.passengerExtraFlows(dayIndex(world.now)) { from, to -> directTrip(from, to) != null }
        val drawingStations = drawing.mapTo(HashSet()) { it.station }
        val classKeeps = world.hooks.fareClassKeeps()
        val flows = ArrayList<PaxDemandPlanFlow>()
        val hourly = ArrayList<Long>()
        for (record in world.passengers) {
            val originDemand = record.demand ?: continue
            if ((originDemand.dailyTrips <= 0L && tourists.pairs[record.station] == null) || !allowsEntry(world, record.station)) continue
            val touristTo = tourists.pairs[record.station]?.keys.orEmpty()
            val candidates = if (touristTo.isEmpty()) {
                drawing
            } else {
                world.passengers.filter { it.demand != null && (it.station in touristTo || it.station in drawingStations) }
            }
            val reached = candidates.mapNotNull { other -> directTrip(record.station, other.station)?.let { other to it } }
            val weights = reached.map { (other, _) -> world.hooks.farWeight(pull[other.station] ?: 0L, record.station, other.station) }
            val shares = apportion(trips(world, originDemand, record.station), weights)
            val recordIndex = world.passengers.indexOfFirst { it.station == record.station }
            for ((pair, shared) in reached.zip(shares)) {
                val (destination, direct) = pair
                val afterTyphoon = DistanceDemandEngine.typhoonTrips(shared, record.station, destination.station, typhoons)
                val afterDistance = world.hooks.distancedTrips(afterTyphoon, record.station, destination.station)
                val afterFare = faredTrips(afterDistance, world.hooks.fareDemandFactor(record.station, destination.station))
                val ordinaryTrips = fareClassKept(afterFare, direct.line, classKeeps)
                val extra = tourists.trips(record.station, destination.station)
                if (Math.addExact(ordinaryTrips, extra) <= 0L) continue
                flows.add(
                    PaxDemandPlanFlow(
                        origin = record.station,
                        record = recordIndex,
                        destination = destination.station,
                        trip = direct,
                        choices = emptyList(),
                    ),
                )
                var hours = eventHourly(
                    trips = ordinaryTrips,
                    origin = record.station,
                    from = originDemand,
                    destination = destination.station,
                    to = checkNotNull(destination.demand),
                    weekend = weekend,
                    tidal = world.tidalDemand,
                    timed = timed,
                )
                if (extra > 0L) {
                    val extraHours = tourists.hourly(record.station, destination.station)
                    hours = List(24) { h -> Math.addExact(hours[h], extraHours[h]) }
                }
                hourly.addAll(hours)
            }
        }
        return (if (flows.isEmpty()) null else PaxDemandPlan(flows, hourly)) to memo
    }

    private data class NetworkDraft(
        val origin: Long,
        val record: Int,
        val destination: StationPassengers,
        val demand: StationDemand,
        val options: List<PaxRouteChoice>,
        val journeys: List<PaxJourney>,
        val ordinary: Long,
        val trips: Long,
    )

    private fun makeNetworkPassengerPlan(
        world: PaxDemandWorld,
        initialMemo: PaxRouteCacheMemo<PaxRouteChoice>,
    ): Pair<PaxDemandPlan?, PaxRouteCacheMemo<PaxRouteChoice>> {
        val weekend = isDemandWeekend(world)
        val drawing = world.passengers.filter {
            ((it.demand?.dailyTrips ?: 0L) > 0L || (it.demand?.hinterland ?: 0L) > 0L) && allowsService(world, it.station)
        }
        val pull = pulls(world, drawing)
        val typhoons = world.hooks.typhoonMultipliers()
        val timed = world.hooks.timedDemandEvents(dayIndex(world.now))
        val graph = world.hooks.buildRouteGraph?.invoke() ?: PaxRouteCacheGraph(emptyList())
        var memo = initialMemo.use(graph)
        val stationIds = world.stations.mapTo(HashSet()) { it.id }
        val searches = PaxRouteSearches(graph)
        val newEntries = HashMap<PaxRouteCachePair, List<PaxRouteChoice>>()

        fun lookupChoices(from: Long, to: Long): List<PaxRouteChoice> {
            val pair = PaxRouteCachePair(origin = from, destination = to)
            newEntries[pair]?.let { return it }
            memo[pair]?.let { return it }
            val found = PassengerRoutesEngine.passengerRouteChoices(stationIds, from, to, searches)
            newEntries[pair] = found
            return found
        }

        val tourists = world.hooks.passengerExtraFlows(dayIndex(world.now)) { from, to ->
            lookupChoices(from, to).isNotEmpty()
        }
        val drawingStations = drawing.mapTo(HashSet()) { it.station }
        val rivals = world.hooks.coachRivals()
        val classKeeps = world.hooks.fareClassKeeps()
        val highSpeedLines = world.lines.filter { it.isHighSpeed }.mapTo(HashSet()) { it.id }
        val drafts = ArrayList<NetworkDraft>()

        world.passengers.forEachIndexed { index, record ->
            val originDemand = record.demand ?: return@forEachIndexed
            if ((originDemand.dailyTrips <= 0L && originDemand.hinterland <= 0L && tourists.pairs[record.station] == null) ||
                !allowsEntry(world, record.station)
            ) {
                return@forEachIndexed
            }
            val touristTo = tourists.pairs[record.station]?.keys.orEmpty()
            val candidates = if (touristTo.isEmpty()) {
                drawing
            } else {
                world.passengers.filter { it.demand != null && (it.station in touristTo || it.station in drawingStations) }
            }
            val reached = candidates.mapNotNull { other ->
                val found = lookupChoices(record.station, other.station)
                val options = ArrayList<PaxRouteChoice>(found.size)
                val journeys = ArrayList<PaxJourney>(found.size)
                for (choice in found) {
                    val journey = choice.route.journey(record.station) ?: continue
                    if (journey in journeys) continue
                    options.add(choice)
                    journeys.add(journey)
                }
                if (options.isEmpty()) null else Triple(other, options, journeys)
            }
            val weights = reached.map { (other, _, _) -> world.hooks.farWeight(pull[other.station] ?: 0L, record.station, other.station) }
            val shares = apportion(trips(world, originDemand, record.station), weights)
            for ((entry, shared) in reached.zip(shares)) {
                val (destination, options, journeys) = entry
                val boards = journeys[0].leg.line
                val afterTyphoon = DistanceDemandEngine.typhoonTrips(shared, record.station, destination.station, typhoons)
                val afterDistance = world.hooks.distancedTrips(afterTyphoon, record.station, destination.station)
                val afterFare = faredTrips(afterDistance, world.hooks.fareDemandFactor(record.station, destination.station))
                val fared = fareClassKept(afterFare, boards, classKeeps)
                val minutes = options.minOf { it.route.totalMinutes }
                val intercity = fareClassKept(
                    world.hooks.intercityTrips(record.station, originDemand, destination.station, checkNotNull(destination.demand), typhoons),
                    boards,
                    classKeeps,
                )
                var ordinary = world.hooks.modeShiftKept(
                    PassengerCrowdingEngine.decayed(fared, minutes),
                    record.station,
                    destination.station,
                    minutes,
                )
                var between = PassengerCrowdingEngine.decayed(intercity, minutes)
                val rival = rivals[record.station]?.get(destination.station)
                if (rival != null) {
                    val fastestRoute = options.minByOrNull { it.route.totalMinutes }?.route
                    val fast = fastestRoute?.legs?.any { it.ride.line in highSpeedLines } ?: false
                    ordinary = world.hooks.coachKept(ordinary, record.station, destination.station, minutes, fast, rival)
                    between = world.hooks.coachKept(between, record.station, destination.station, minutes, fast, rival)
                }
                val nonTourist = Math.addExact(ordinary, between)
                val extra = tourists.trips(record.station, destination.station)
                val total = Math.addExact(nonTourist, extra)
                if (total <= 0L) continue
                drafts.add(
                    NetworkDraft(
                        origin = record.station,
                        record = index,
                        destination = destination,
                        demand = originDemand,
                        options = options,
                        journeys = journeys,
                        ordinary = nonTourist,
                        trips = total,
                    ),
                )
            }
        }
        if (newEntries.isNotEmpty()) memo = memo.with(newEntries)

        val crowdingPaths = graph.paths.map { path ->
            PaxCrowdingPath(
                line = path.searched.line,
                pattern = path.searched.pattern?.toInt(),
                outbound = path.searched.direction == PaxJourneyDirection.OUTBOUND,
                stations = path.searched.stations,
                runSeconds = path.searched.runSeconds,
                dailyCapacity = path.dailyCapacity,
            )
        }
        fun toCrowdingRoute(route: PaxRoute): PaxCrowdingRoute = PaxCrowdingRoute(
            legs = route.legs.map { leg ->
                PaxCrowdingLeg(
                    line = leg.ride.line,
                    pattern = leg.ride.pattern?.toInt(),
                    outbound = leg.ride.direction == PaxJourneyDirection.OUTBOUND,
                    from = leg.ride.from,
                    to = leg.ride.to,
                )
            },
            totalMinutes = route.totalMinutes,
        )

        val used = HashMap<PaxCrowdingSegment, Long>()
        for (draft in drafts) {
            val shares = apportion(draft.trips, draft.options.map { it.weight })
            for ((option, share) in draft.options.zip(shares)) {
                if (share <= 0L) continue
                for (segment in PassengerCrowdingEngine.segments(toCrowdingRoute(option.route), crowdingPaths).orEmpty()) {
                    used[segment] = Math.addExact(used[segment] ?: 0L, share)
                }
            }
        }

        val flows = ArrayList<PaxDemandPlanFlow>(drafts.size)
        val hourly = ArrayList<Long>(drafts.size * 24)
        for (draft in drafts) {
            val weights = PassengerCrowdingEngine.crowdedWeights(
                draft.options.map { toCrowdingRoute(it.route) },
                used,
                crowdingPaths,
            )
            val choices = draft.journeys.zip(weights) { journey, weight -> PaxDemandPlanChoice(journey, weight) }
            val first = choices[0].journey.leg
            flows.add(
                PaxDemandPlanFlow(
                    origin = draft.origin,
                    record = draft.record,
                    destination = draft.destination.station,
                    trip = PassengerTrip(line = first.line, direction = first.direction),
                    choices = choices,
                ),
            )
            var hours = eventHourly(
                trips = draft.ordinary,
                origin = draft.origin,
                from = draft.demand,
                destination = draft.destination.station,
                to = checkNotNull(draft.destination.demand),
                weekend = weekend,
                tidal = world.tidalDemand,
                timed = timed,
            )
            if (draft.trips > draft.ordinary) {
                val extraHours = tourists.hourly(draft.origin, draft.destination.station)
                hours = List(24) { h -> Math.addExact(hours[h], extraHours[h]) }
            }
            hourly.addAll(hours)
        }
        return (if (flows.isEmpty()) null else PaxDemandPlan(flows, hourly)) to memo
    }

    /** Loads or compiles the release plan and extracts current remainders (iOS `GameWorld.passengerRelease()`). */
    fun passengerRelease(world: PaxDemandWorld): Pair<PaxDemandWorld, PaxDemandRelease?> {
        val temples = world.hooks.companySightAttractions()
        val civic = world.civicRiderBuildings
        val stars = world.hooks.tourismStars()
        val day = demandDay(world)
        var cache = world.passengerPlan
        if (cache.hasPlan && (
                cache.day != day ||
                    cache.stars != stars ||
                    cache.temples != temples ||
                    cache.civic != civic ||
                    cache.airports != world.airportStations ||
                    cache.coaches != world.coachStations
                )
        ) {
            cache = PaxDemandPlanCache()
        }
        var memo = world.passengerRouteMemo
        if (!cache.hasPlan) {
            val key = if (world.passengerRoutingMode == PaxJourneyRoutingMode.NETWORK) {
                world.planKeySupplier?.invoke(world)
            } else {
                null
            }
            val (compiled, updatedMemo) = makePassengerPlan(world, memo)
            memo = updatedMemo
            cache = PaxDemandPlanCache(
                hasPlan = true,
                plan = compiled,
                key = key,
                day = day,
                stars = stars,
                temples = temples,
                civic = civic,
                airports = world.airportStations,
                coaches = world.coachStations,
            )
        }
        val updatedWorld = world.copy(passengerPlan = cache, passengerRouteMemo = memo)
        val plan = cache.plan ?: return updatedWorld to null
        val remainders = LongArray(plan.flows.size)
        var index = 0
        while (index < plan.flows.size) {
            val origin = plan.flows[index].origin
            val kept = world.passengers.first { it.station == origin }.remainders
            var next = 0
            while (index < plan.flows.size && plan.flows[index].origin == origin) {
                val destination = plan.flows[index].destination
                while (next < kept.size && kept[next].destination < destination) next += 1
                if (next < kept.size && kept[next].destination == destination) {
                    remainders[index] = kept[next].value
                }
                index += 1
            }
        }
        return updatedWorld to PaxDemandRelease(plan = plan, remainders = remainders.toList())
    }

    /** Releases one minute's interpolated share of every flow (iOS `GameWorld.releasePassengers(at:_:)`). */
    fun releasePassengers(
        world: PaxDemandWorld,
        now: GameTime,
        release: PaxDemandRelease,
    ): Pair<PaxDemandWorld, PaxDemandRelease> {
        val minuteOfDay = TourismEngine.minuteOfDay(now)
        val minute = if (world.tidalDemand) (minuteOfDay + 1_410) % 1_440 else minuteOfDay
        val hour = minute / 60
        val next = (hour + 1) % 24
        val into = (minute % 60).toLong()
        val plan = release.plan
        val unopened = linesNotYetRunning(world, now)
        val expanded = world.expandedStationCapacities
        val remainders = release.remainders.toLongArray()
        val updatedPassengers = world.passengers.toMutableList()
        val updatedBalances = world.passengerRouteBalances.toMutableList()

        for (index in plan.flows.indices) {
            val share = Math.addExact(
                Math.multiplyExact(60L - into, plan.hourly[24 * index + hour]),
                Math.multiplyExact(into, plan.hourly[24 * index + next]),
            )
            val total = Math.addExact(remainders[index], share)
            remainders[index] = total % RELEASE_UNIT
            val count = total / RELEASE_UNIT
            if (count <= 0L) continue
            val flow = plan.flows[index]
            val recordIndex = updatedPassengers.indexOfFirst { it.station == flow.origin }
            if (recordIndex < 0) continue
            val capacity = if (expanded.isEmpty()) {
                StationPassengers.CAPACITY
            } else {
                expanded[flow.origin] ?: StationPassengers.CAPACITY
            }
            if (flow.choices.isEmpty()) {
                if (flow.trip.line in unopened) continue
                updatedPassengers[recordIndex] = updatedPassengers[recordIndex].release(
                    count = count,
                    destination = flow.destination,
                    trip = flow.trip,
                    now = now,
                    capacity = capacity,
                )
            } else {
                val shares = allocateRouteRelease(count, flow.origin, flow, updatedBalances)
                for ((choice, part) in flow.choices.zip(shares)) {
                    if (part <= 0L) continue
                    if (unopened.isNotEmpty() && choice.journey.legs.any { it.line in unopened }) continue
                    updatedPassengers[recordIndex] = updatedPassengers[recordIndex].release(
                        count = part,
                        journey = choice.journey,
                        now = now,
                        capacity = capacity,
                    )
                }
            }
        }
        return world.copy(
            passengers = updatedPassengers,
            passengerRouteBalances = updatedBalances,
        ) to release.copy(remainders = remainders.toList())
    }

    /** Lines bought today whose runs are all marked done through today (iOS `GameWorld.linesNotYetRunning(at:)`). */
    fun linesNotYetRunning(world: PaxDemandWorld, now: GameTime): Set<Long> {
        if (world.acquisitions.isEmpty()) return emptySet()
        val today = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_DAY)
        val unopened = HashSet<Long>()
        for (acquisition in world.acquisitions) {
            if (acquisition.day != today) continue
            val id = acquisition.line ?: continue
            val line = world.lines.firstOrNull { it.id == id } ?: continue
            if (line.runDays.isNotEmpty() && line.runDays.all { it == today }) {
                unopened.add(id)
            }
        }
        return unopened
    }

    private fun allocateRouteRelease(
        count: Long,
        origin: Long,
        flow: PaxDemandPlanFlow,
        balances: MutableList<PaxJourneyRouteBalance>,
    ): List<Long> {
        val choices = flow.choices
        val journeys = choices.map { it.journey }
        val weights = choices.map { it.weight }
        val index = balances.indexOfFirst { it.origin == origin && it.destination == flow.destination }
        val existing = if (index >= 0) balances[index] else null
        val state = if (existing == null || existing.journeys != journeys || existing.weights != weights) {
            PaxJourneyRouteBalance(
                origin = origin,
                destination = flow.destination,
                journeys = journeys,
                weights = weights,
                balances = List(choices.size) { 0L },
            )
        } else {
            existing
        }
        val allocation = state.allocate(count)
        if (index >= 0) {
            balances[index] = allocation.balance
        } else {
            val insert = balances.indexOfFirst {
                it.origin > origin || (it.origin == origin && it.destination > flow.destination)
            }.let { if (it < 0) balances.size else it }
            balances.add(insert, allocation.balance)
        }
        return allocation.shares
    }

    /** Saves [release]'s ending remainders back into each origin's record (iOS `GameWorld.keepRemainders(of:)`). */
    fun keepRemainders(world: PaxDemandWorld, release: PaxDemandRelease): PaxDemandWorld {
        val updatedPassengers = world.passengers.toMutableList()
        val flows = release.plan.flows
        var index = 0
        while (index < flows.size) {
            val origin = flows[index].origin
            val updates = ArrayList<DemandRemainder>()
            while (index < flows.size && flows[index].origin == origin) {
                updates.add(DemandRemainder(destination = flows[index].destination, value = release.remainders[index]))
                index += 1
            }
            val recordIndex = updatedPassengers.indexOfFirst { it.station == origin }
            if (recordIndex >= 0) {
                updatedPassengers[recordIndex] = updatedPassengers[recordIndex].updateRemainders(updates)
            }
        }
        return world.copy(passengers = updatedPassengers)
    }

    // endregion

    // region Validation

    /** Validates every passenger record, waiting group, remainder and route balance (iOS `GameWorld.passengerProblem()`). */
    fun passengerProblem(world: PaxDemandWorld): String? {
        if (!world.passengers.zipWithNext().all { (a, b) -> a.station < b.station }) {
            return "Passenger records must be listed once each, by ascending station."
        }
        val valid = servedWaitingLegs(world, onFreightLines = true)
        val stationsById = world.stations.associateBy { it.id }
        val stationPoints = world.stations.associate { it.id to it.point }
        val currentDayTruncated = world.now.seconds / 86_400L
        for (record in world.passengers) {
            val id = record.station
            val standing = stationsById[id]
                ?: return "Passengers wait at station $id, which does not exist."
            if (record.waitingCount > standing.capacity) {
                return "More passengers wait at station $id than it holds."
            }
            val lastFullDay = record.lastFullDay
            if (lastFullDay != null && lastFullDay > currentDayTruncated) {
                return "Station $id was full on a day still to come."
            }
            for (group in record.waiting) {
                if (!isServed(world, group, id, checkingLeg = { it in valid }, onFreightLines = true)) {
                    return "Passengers at station $id $WAITING_FOR_NO_TRIP"
                }
                val journey = group.journey
                if (journey != null && world.passengers.none { it.station == journey.origin && it.released > 0L }) {
                    return "A transfer group at station $id has no releasing origin."
                }
                if (group.since >= world.now) {
                    return "Passengers at station $id were released at or after the current minute."
                }
            }
            for (remainder in record.remainders) {
                if (remainder.destination == id || remainder.destination !in stationsById) {
                    return "Station $id keeps a remainder for a station it cannot send passengers to."
                }
            }
        }
        val balancesOrdered = world.passengerRouteBalances.zipWithNext().all { (a, b) ->
            a.origin < b.origin || (a.origin == b.origin && a.destination < b.destination)
        }
        if (!balancesOrdered) {
            return "Route balances must be listed once per OD pair, in order."
        }
        for (balance in world.passengerRouteBalances) {
            val basicValid = world.passengerRoutingMode == PaxJourneyRoutingMode.NETWORK &&
                balance.origin != balance.destination &&
                balance.origin in stationsById &&
                balance.destination in stationsById &&
                balance.journeys.size in 1..MAXIMUM_BALANCE_JOURNEYS &&
                balance.journeys.toSet().size == balance.journeys.size &&
                balance.weights.size == balance.journeys.size &&
                balance.balances.size == balance.journeys.size &&
                balance.weights.all { it in 1L..MAXIMUM_BALANCE_WEIGHT } &&
                balance.journeys.all { it.current == 0 && it.origin == balance.origin && it.destination == balance.destination } &&
                balance.journeys.all { journey ->
                    journey.legs.zipWithNext().all { (prev, next) ->
                        PassengerRoutesEngine.connects(stationPoints, prev, next, world.hooks.areLinkedForTransfer)
                    }
                }
            if (!basicValid) return "An OD route balance is invalid."
            val sum = balance.weights.fold(0L, Math::addExact)
            val balanceSum = balance.balances.fold(0L) { acc, value ->
                if (value !in -sum..sum) return "An OD route balance is invalid."
                Math.addExact(acc, value)
            }
            if (balanceSum != 0L) return "An OD route balance is invalid."
        }
        return null
    }

    // endregion

    // region Internal helper

    private fun currentTouristFlows(
        world: PaxDemandWorld,
        sharedGraph: PaxRouteCacheGraph? = null,
        precomputedMemo: PaxRouteCacheMemo<PaxRouteChoice>? = null,
        shouldContinue: () -> Boolean = { true },
    ): TouristFlows {
        var stopped = false
        fun keepsGoing(): Boolean {
            if (stopped) return false
            if (!shouldContinue()) {
                stopped = true
                return false
            }
            return true
        }
        if (!world.hasPassengerExtraFlows || !keepsGoing()) return TouristFlows()
        val graph = sharedGraph ?: if (world.passengerRoutingMode == PaxJourneyRoutingMode.NETWORK) {
            world.hooks.buildRouteGraph?.invoke()
        } else {
            null
        }
        val day = dayIndex(world.now)
        if (graph == null) {
            return world.hooks.passengerExtraFlows(day) { from, to ->
                if (!keepsGoing()) return@passengerExtraFlows false
                passengerTrip(world, from, to) != null
            }
        }
        val stationIds = world.stations.mapTo(HashSet()) { it.id }
        val searches = PaxRouteSearches(graph)
        val reached = HashMap<PaxRouteCachePair, Boolean>()
        return world.hooks.passengerExtraFlows(day) { from, to ->
            if (!keepsGoing()) return@passengerExtraFlows false
            val pair = PaxRouteCachePair(origin = from, destination = to)
            reached[pair]?.let { return@passengerExtraFlows it }
            val cached = precomputedMemo?.get(pair)
            val answer = if (cached != null) {
                cached.isNotEmpty()
            } else {
                PassengerRoutesEngine.hasPassengerRouteChoice(stationIds, from, to, searches)
            }
            reached[pair] = answer
            answer
        }
    }

    // endregion
}
