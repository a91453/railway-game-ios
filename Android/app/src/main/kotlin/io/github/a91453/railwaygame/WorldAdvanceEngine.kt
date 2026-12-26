package io.github.a91453.railwaygame

/*
 * Decision 2216 (Android 1:1 port of Stage W2a/W2b/W2c/T/U/U2/V2/V3/G1a/G1c and
 * ARCHITECTURE decisions 59, 172, 209, 221, 248, 278, 379, 400, 504, 535, 542,
 * 666, 716, 731, 758, 910, 912, 1104, 1398, 1674, 1800 and 2171):
 * `Sources/GameCore/Railway/WorldAdvance.swift`, rule for rule, over plain
 * values.
 *
 * Implements clock control (`pause`, `resume`, `setSpeed`), day-end
 * `reachedStations`, exact minute arithmetic (`time(_:plusMinutes:)`,
 * `minutes(from:until:)`), `DispatchMemo` / `ScheduledService` / `RunDepotQuery`,
 * and the full `advance(ticks:)` simulation loop including closing-edge
 * invalidation, Stage U2 authority extension, whole-minute midnight / road
 * growth / venue / freight / accounts / passenger / dispatch sequence, Stage V3
 * traffic plan & visit recording, Stage V2 deadlock rescue chain, exact
 * multi-second step shortening, exact idle minute-skip shortcut, `RouteMemo`
 * lend/keep/reset, misbuild refund pruning, and post-step track closure.
 *
 * All new types are nested inside [WorldAdvanceEngine] to guarantee zero
 * top-level symbol collisions with existing engines or parallel branches.
 * Reuses [GameClock], [GameTime], [GameSpeed], [GameError], [GameErrorOutcome],
 * [RoadGrid], [EconomyMode], and [PaxJourneyRoutingMode] directly without
 * modifying any existing file.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). GameCore stays the sole authority for a running
 * game; change iOS first (tests lock the Swift source SHA-256).
 */

/** Simulation clock controls, day-end station reach, and `advance(ticks:)` loop (`WorldAdvance.swift`). */
internal object WorldAdvanceEngine {
    // region Constants

    /** Seconds per game minute (`GameTime.secondsPerMinute`). */
    const val SECONDS_PER_MINUTE: Long = GameTime.SECONDS_PER_MINUTE

    /** Seconds per game day (`GameTime.secondsPerDay`). */
    const val SECONDS_PER_DAY: Long = GameTime.SECONDS_PER_DAY

    /** Days between monthly road-grid growth ticks (`RoadGrid.growthDays`, decision 400). */
    const val ROAD_GROWTH_DAYS: Long = RoadGrid.GROWTH_DAYS

    // endregion

    // region Data structures

    /** Key of `DispatchMemo.scheduledServices` (`GameWorld.ScheduledService`). */
    data class ScheduledService(
        val line: Long,
        val pattern: Int?,
    )

    /**
     * Key of `DispatchMemo.runDepotTrips` (`GameWorld.RunDepotQuery`,
     * decisions 221, 535 and 1398).
     */
    data class RunDepotQuery(
        val train: Long,
        val from: EmptyRunPlatPlacement,
        val to: Long,
        val way: EmptyRunPlatRingDirection? = null,
        val lane: EmptyRunPlatLane? = null,
    )

    /**
     * Per-advance dispatch memo matching all 11 fields of
     * `GameWorld.DispatchMemo` (including decision 2171's `deadlocked`).
     */
    class DispatchMemo<DirMemo>(
        val directions: DirMemo,
        val journeys: MutableMap<Long, MutableMap<Int, Any?>> = HashMap(),
        val capacityLayouts: MutableMap<Long, Any> = HashMap(),
        val capacities: MutableMap<Long, MutableMap<Int, Any?>> = HashMap(),
        val outerCapacityJourneys: MutableMap<Long, Any?> = HashMap(),
        val trips: MutableMap<Long, Pair<EmptyRunPlatPlacement, Any?>> = HashMap(),
        val depotTrips: MutableMap<Long, Pair<EmptyRunPlatPlacement, Any?>> = HashMap(),
        val runDepotTrips: MutableMap<RunDepotQuery, DepotEngine.Kept<Any>> = HashMap(),
        val scheduledServices: MutableMap<ScheduledService, Boolean> = HashMap(),
        val platformChanges: MutableMap<Any, Any> = HashMap(),
        var deadlocked: DepotTurnBackEngine.DeadlockedTrains? = null,
    )

    /** Result of `runServices(at:unroutable:held:turningAside:memo:)`. */
    data class RunServicesResult(
        val changed: Boolean,
        val turningAside: Boolean,
    )

    /**
     * A held departure due now (`HeldRoute`), exposing at least the train ID
     * removed when Phase 1b resolves a deadlock/berth/make-way/crossing.
     */
    interface HeldDepartureRef {
        val trainId: TrainID
    }

    /**
     * Cached passenger plan view inspected by [reachedStations] and [advance]
     * (`GameWorld.PassengerPlanCache`).
     */
    interface PlanCacheView<PlanKey> {
        /** Whether `plan != nil` (outer optional populated). */
        val hasPlan: Boolean
        val key: PlanKey?
        val day: Long?
    }

    /**
     * Host world callbacks driving every subsystem invoked by [reachedStations]
     * and [advance] in Swift's exact statement order.
     */
    interface AdvanceOps<
        W,
        DirMemo,
        RouteKey,
        ServiceKey,
        PlanKey,
        PlanCache : PlanCacheView<PlanKey>,
        Release,
        ServiceLevels,
        TrafficPlan,
        TrafficKey,
        Held : HeldDepartureRef,
        TrainSnapshot,
        MoveEntry,
    > {
        // Clock & basic flags
        fun clock(world: W): GameClock
        fun setClock(world: W, clock: GameClock)
        fun copyWorld(world: W): W

        fun passengerRoutingMode(world: W): PaxJourneyRoutingMode
        fun hasTownGrowth(world: W): Boolean
        fun accountsMode(world: W): EconomyMode
        fun hasDemandEvents(world: W): Boolean
        fun hasTourism(world: W): Boolean
        fun hasAirports(world: W): Boolean
        fun hasAirRoutes(world: W): Boolean
        fun hasCoachStops(world: W): Boolean
        fun hasRoads(world: W): Boolean
        fun hasFreight(world: W): Boolean
        fun hasWaitingPassengers(world: W): Boolean
        fun hasClosingEdges(world: W): Boolean
        fun hasSpacingAllowances(world: W): Boolean
        fun clearSpacingAllowances(world: W)
        fun demandDay(world: W): Long?
        fun misbuildRefundWindowSeconds(world: W): Long

        // Memos & RouteMemo
        fun newDispatchMemo(): DispatchMemo<DirMemo>
        fun routeKey(world: W): RouteKey
        fun serviceKey(world: W): ServiceKey
        fun lendRouteMemo(world: W, memo: DispatchMemo<DirMemo>, key: RouteKey)
        fun lendServiceMemo(world: W, memo: DispatchMemo<DirMemo>, key: ServiceKey)
        fun keepRouteMemo(world: W, memo: DispatchMemo<DirMemo>, key: RouteKey)
        fun resetRouteMemo(world: W)
        fun keepServiceMemo(world: W, memo: DispatchMemo<DirMemo>, key: ServiceKey)

        // Passenger plan & release
        fun passengerPlan(world: W): PlanCache
        fun emptyPassengerPlan(): PlanCache
        fun setPassengerPlan(world: W, plan: PlanCache)
        fun passengerPlanKey(world: W): PlanKey
        fun passengerRelease(world: W): Release?
        fun reachedStationsOf(release: Release): Map<StationID, Int>
        fun keepRemainders(world: W, release: Release)
        fun serviceLevels(world: W, at: GameTime): ServiceLevels
        fun nextLineChangeAfter(world: W, after: GameTime): GameTime?

        // Track closure
        fun closeTrackTrainsHaveLeft(world: W): Boolean

        // Stage U2 authority extension
        fun extendAuthorities(world: W, memo: DirMemo): Boolean

        // Midnight / daily / per-minute world updates
        fun growRoads(world: W)
        fun growTowns(world: W, reached: Map<StationID, Int>)
        fun startDemandEventDay(world: W, day: Long)
        fun closeTourismDay(world: W, day: Long)
        fun closeAirportDay(world: W, day: Long, at: GameTime)
        fun closeCoachDay(world: W, day: Long)
        fun closeVenueDay(world: W, day: Long)

        fun tickFreight(world: W, at: GameTime)
        fun settleAccounts(world: W, at: GameTime, memo: DispatchMemo<DirMemo>)
        fun sendWaitingPassengersHome(world: W, at: GameTime)
        fun sendImpatientPassengersAway(world: W, at: GameTime)
        fun releasePassengers(world: W, at: GameTime, release: Release): Release
        fun dispatchTrains(world: W, memo: DispatchMemo<DirMemo>): Boolean

        // Phase 1: Stage V3 traffic plan & service execution
        fun clearStepTraffic(memo: DirMemo)
        fun setStepTraffic(memo: DirMemo, traffic: TrafficPlan)
        fun trafficPlan(world: W, memo: DirMemo): TrafficPlan
        fun memoTrafficKey(memo: DirMemo): TrafficKey?
        fun trafficPlanKey(world: W): TrafficKey
        fun trafficHasWaits(traffic: TrafficPlan): Boolean
        fun recordTrafficVisits(world: W, traffic: TrafficPlan, before: List<TrainSnapshot>?)
        fun snapshotTrains(world: W): List<TrainSnapshot>
        fun runServices(
            world: W,
            at: GameTime,
            unroutable: MutableSet<TrainID>,
            held: MutableList<Held>,
            memo: DispatchMemo<DirMemo>,
        ): RunServicesResult

        // Phase 1b: Stage V2 deadlock / berth / make-way / loop crossing
        fun resolveDeadlock(world: W, memo: DispatchMemo<DirMemo>): TrainID?
        fun changeBerth(world: W, memo: DispatchMemo<DirMemo>): TrainID?
        fun makeWayForDepot(world: W, memo: DispatchMemo<DirMemo>): TrainID?
        fun settingOffToCross(world: W, memo: DispatchMemo<DirMemo>): TrainID?

        // Span shortening & movement
        fun solveRuns(world: W)
        fun assessSpacing(world: W, start: GameTime, memo: DirMemo)
        fun nextServiceEvent(world: W, after: GameTime, memo: DirMemo): GameTime?
        fun secondsUntilARouteEnds(world: W, start: GameTime, within: Long, memo: DirMemo): Long?
        fun hasFollowingTrain(world: W, memo: DirMemo): Boolean
        fun secondsUntilARouteFrees(
            world: W,
            held: List<Held>,
            start: GameTime,
            within: Long,
            moves: MutableMap<Long, MoveEntry>,
            memo: DispatchMemo<DirMemo>,
        ): Long?

        fun secondsUntilTrafficChanges(
            world: W,
            traffic: TrafficPlan,
            start: GameTime,
            within: Long,
            memo: DirMemo,
        ): Long?

        /** Applies precomputed [move] to `trains`, `spacingAllowances`, `switchLies`, returning whether any train moved. */
        fun applyMove(world: W, move: MoveEntry): Boolean
        fun moveTrains(world: W, start: GameTime, span: Long, memo: DirMemo): Boolean
        fun dropRunsHeldUp(world: W, endingAt: GameTime, memo: DirMemo): Boolean
        fun recordArrivals(world: W): Boolean

        // Idle skip wakes
        fun wholeMinutesUntilNextServiceEvent(world: W, passengersWaiting: Boolean): Long?
        fun minutesUntilNextDispatch(world: W, memo: DispatchMemo<DirMemo>): Long?
        fun minutesUntilLineWaitsChange(world: W, memo: DispatchMemo<DirMemo>): Long?

        // Post-advance housekeeping
        fun pruneMisbuildRefunds(world: W, at: GameTime, windowSeconds: Long)
    }

    // endregion

    // region Time helpers

    /** Pauses [clock] (`GameWorld.pause()`). */
    fun pause(clock: GameClock): GameClock = clock.pause()

    /** Resumes [clock] (`GameWorld.resume()`). */
    fun resume(clock: GameClock): GameClock = clock.resume()

    /** Sets [clock] to [speed] (`GameWorld.setSpeed(_:)`). */
    fun setSpeed(clock: GameClock, speed: GameSpeed): GameClock = clock.setSpeed(speed)

    /**
     * [time] plus [minutes] whole minutes, or `null` on 64-bit overflow
     * (`GameWorld.time(_:plusMinutes:)`).
     */
    fun timePlusMinutes(time: GameTime, minutes: Long): GameTime? {
        val high = Math.multiplyHigh(minutes, SECONDS_PER_MINUTE)
        val seconds = minutes * SECONDS_PER_MINUTE
        if (high != seconds shr 63) return null
        val sum = time.seconds + seconds
        if (((time.seconds xor sum) and (seconds xor sum)) < 0L) return null
        return GameTime(sum)
    }

    /**
     * Whole minutes from [now] (start of a minute) until the start of the first
     * minute at or after [until]; [Long.MAX_VALUE] on signed 64-bit overflow
     * (`GameWorld.minutes(from:until:)`).
     */
    fun minutes(from: GameTime, until: GameTime): Long {
        val gap = until.seconds - from.seconds
        val overflow = ((until.seconds xor from.seconds) and (until.seconds xor gap)) < 0L
        if (overflow) return Long.MAX_VALUE
        return gap / SECONDS_PER_MINUTE + if (gap % SECONDS_PER_MINUTE == 0L) 0L else 1L
    }

    /**
     * [time] plus [seconds], saturating to [Long.MIN_VALUE]/[Long.MAX_VALUE] on
     * signed 64-bit overflow (`GameWorld.saturating(_:plus:)`).
     */
    fun saturatingPlus(time: GameTime, seconds: Long): GameTime {
        val sum = time.seconds + seconds
        val overflow = ((time.seconds xor sum) and (seconds xor sum)) < 0L
        return GameTime(if (overflow) (if (seconds < 0L) Long.MIN_VALUE else Long.MAX_VALUE) else sum)
    }

    /** Game day index containing [time], floor-divided (`GameWorld.dayIndex(of:)`). */
    fun dayIndex(of: GameTime): Long = GameTime.floorDivide(of.seconds, SECONDS_PER_DAY)

    /**
     * Whole minutes from [now] until the next midnight (0 if [now] is at
     * midnight), matching `WorldAdvance.swift`'s `dayWake` calculation without
     * multiplying back.
     */
    fun dayWakeMinutes(now: GameTime): Long {
        val intoDay = (now.seconds % SECONDS_PER_DAY + SECONDS_PER_DAY) % SECONDS_PER_DAY
        val left = (SECONDS_PER_DAY - intoDay) % SECONDS_PER_DAY
        return (left + SECONDS_PER_MINUTE - 1L) / SECONDS_PER_MINUTE
    }

    // endregion

    // region Day-end station reach

    /**
     * Destinations reached per origin in the plan of the day ending at midnight
     * [now] (`GameWorld.reachedStations(endingDayAt:release:workedOutAt:ended:)`).
     */
    fun <
        W,
        DirMemo,
        RouteKey,
        ServiceKey,
        PlanKey,
        PlanCache : PlanCacheView<PlanKey>,
        Release,
        ServiceLevels,
        TrafficPlan,
        TrafficKey,
        Held : HeldDepartureRef,
        TrainSnapshot,
        MoveEntry,
    > reachedStations(
        world: W,
        endingDayAt: GameTime,
        release: Release?,
        workedOutAt: GameTime,
        ended: PlanCache,
        ops: AdvanceOps<
            W,
            DirMemo,
            RouteKey,
            ServiceKey,
            PlanKey,
            PlanCache,
            Release,
            ServiceLevels,
            TrafficPlan,
            TrafficKey,
            Held,
            TrainSnapshot,
            MoveEntry,
        >,
    ): Map<StationID, Int> {
        if (!ops.hasTownGrowth(world) || ops.accountsMode(world) != EconomyMode.MANAGEMENT) {
            return emptyMap()
        }
        if (workedOutAt < endingDayAt || endingDayAt.seconds == Long.MIN_VALUE) {
            return release?.let { ops.reachedStationsOf(it) } ?: emptyMap()
        }
        val day = ops.copyWorld(world)
        ops.setClock(day, GameClock(now = GameTime(endingDayAt.seconds - 1L)))
        ops.setPassengerPlan(day, ops.emptyPassengerPlan())
        if (ops.passengerRoutingMode(world) == PaxJourneyRoutingMode.NETWORK) {
            val key = ops.passengerPlanKey(day)
            val current = ops.passengerPlan(world)
            val reused = listOf(ended, current).firstOrNull { it.hasPlan && it.key == key }
            if (reused != null) {
                ops.setPassengerPlan(day, reused)
            }
        }
        return ops.passengerRelease(day)?.let { ops.reachedStationsOf(it) } ?: emptyMap()
    }

    // endregion

    // region Main simulation step loop

    /**
     * Advances [world] by [ticks] ticks at its current speed (`GameWorld.advance(ticks:)`).
     *
     * Precondition: `ticks >= 0`.
     * Returns [GameErrorOutcome.Refused] with [GameError.ClockOverflow] without
     * mutating [world] if the batch would overflow [GameTime].
     */
    fun <
        W,
        DirMemo,
        RouteKey,
        ServiceKey,
        PlanKey,
        PlanCache : PlanCacheView<PlanKey>,
        Release,
        ServiceLevels,
        TrafficPlan,
        TrafficKey,
        Held : HeldDepartureRef,
        TrainSnapshot,
        MoveEntry,
    > advance(
        world: W,
        ticks: Int,
        ops: AdvanceOps<
            W,
            DirMemo,
            RouteKey,
            ServiceKey,
            PlanKey,
            PlanCache,
            Release,
            ServiceLevels,
            TrafficPlan,
            TrafficKey,
            Held,
            TrainSnapshot,
            MoveEntry,
        >,
    ): GameErrorOutcome<Unit> {
        val steps = ops.clock(world).basicSteps(ticks.toLong())
            ?: return GameErrorOutcome.Refused(GameError.ClockOverflow)
        ops.setClock(world, ops.clock(world).keep(steps.pendingTenths))
        var remaining = steps.seconds
        val unroutable = HashSet<TrainID>()
        var memo = ops.newDispatchMemo()
        val routeKey: RouteKey? = if (remaining > 0L) ops.routeKey(world) else null
        if (routeKey != null) {
            ops.lendRouteMemo(world, memo, routeKey)
        }
        val serviceKey: ServiceKey? = if (remaining > 0L) ops.serviceKey(world) else null
        if (serviceKey != null) {
            ops.lendServiceMemo(world, memo, serviceKey)
        }
        var held = ArrayList<Held>()
        var endedPlan = ops.passengerPlan(world)
        if (remaining > 0L && ops.passengerRoutingMode(world) == PaxJourneyRoutingMode.NETWORK) {
            val currentPlan = ops.passengerPlan(world)
            if (currentPlan.hasPlan && currentPlan.key != ops.passengerPlanKey(world)) {
                ops.setPassengerPlan(world, ops.emptyPassengerPlan())
            }
        }
        var release: Release? = if (remaining > 0L) ops.passengerRelease(world) else null
        var releasedFrom = ops.clock(world).now
        var passengerLevels = ops.serviceLevels(world, ops.clock(world).now)
        val minute = SECONDS_PER_MINUTE

        while (remaining > 0L) {
            if (ops.hasClosingEdges(world) && ops.closeTrackTrainsHaveLeft(world)) {
                release?.let { ops.keepRemainders(world, it) }
                unroutable.clear()
                memo = ops.newDispatchMemo()
                endedPlan = ops.passengerPlan(world)
                release = ops.passengerRelease(world)
                releasedFrom = ops.clock(world).now
                passengerLevels = ops.serviceLevels(world, ops.clock(world).now)
            }
            val start = ops.clock(world).now
            var changed = false
            if (ops.extendAuthorities(world, memo.directions)) {
                changed = true
            }
            if (start.isWholeMinute) {
                if (ops.passengerRoutingMode(world) == PaxJourneyRoutingMode.NETWORK) {
                    val levels = ops.serviceLevels(world, start)
                    if (levels != passengerLevels) {
                        release?.let { ops.keepRemainders(world, it) }
                        endedPlan = ops.passengerPlan(world)
                        ops.setPassengerPlan(world, ops.emptyPassengerPlan())
                        release = ops.passengerRelease(world)
                        releasedFrom = start
                        passengerLevels = levels
                    }
                }
                val isMidnightSecond = start.seconds % SECONDS_PER_DAY == 0L
                val midnight = (
                    ops.hasDemandEvents(world) ||
                        ops.hasTownGrowth(world) ||
                        ops.hasTourism(world) ||
                        ops.hasAirports(world) ||
                        ops.hasAirRoutes(world) ||
                        ops.hasCoachStops(world)
                    ) && isMidnightSecond
                if (ops.hasRoads(world) && isMidnightSecond) {
                    val day = dayIndex(start)
                    if (day > 0L && day % ROAD_GROWTH_DAYS == 0L) {
                        ops.growRoads(world)
                    }
                }
                if (midnight) {
                    val day = dayIndex(start)
                    val reached = reachedStations(
                        world = world,
                        endingDayAt = start,
                        release = release,
                        workedOutAt = releasedFrom,
                        ended = endedPlan,
                        ops = ops,
                    )
                    ops.growTowns(world, reached)
                    ops.startDemandEventDay(world, day)
                    ops.closeTourismDay(world, day - 1L)
                    ops.closeAirportDay(world, day - 1L, start)
                    ops.closeCoachDay(world, day - 1L)
                }
                if (isMidnightSecond) {
                    ops.closeVenueDay(world, dayIndex(start) - 1L)
                }
                val demandDayNow = ops.demandDay(world)
                if (midnight || (demandDayNow != null && ops.passengerPlan(world).day != demandDayNow)) {
                    release?.let { ops.keepRemainders(world, it) }
                    endedPlan = ops.passengerPlan(world)
                    ops.setPassengerPlan(world, ops.emptyPassengerPlan())
                    release = ops.passengerRelease(world)
                    releasedFrom = start
                }
                ops.tickFreight(world, start)
                ops.settleAccounts(world, start, memo)
                ops.sendWaitingPassengersHome(world, start)
                ops.sendImpatientPassengersAway(world, start)
                val activeRelease = release
                if (activeRelease != null) {
                    release = ops.releasePassengers(world, start, activeRelease)
                }
                if (ops.dispatchTrains(world, memo)) {
                    changed = true
                }
            }

            // Phase 1: Stage V3 traffic plan and service dwells/departures.
            held = ArrayList()
            ops.clearStepTraffic(memo.directions)
            val traffic = ops.trafficPlan(world, memo.directions)
            val trafficKey = ops.memoTrafficKey(memo.directions)
            ops.setStepTraffic(memo.directions, traffic)
            ops.recordTrafficVisits(world, traffic, before = null)
            val services = ops.runServices(world, start, unroutable, held, memo)
            if (services.changed) {
                changed = true
            }
            val turningAside = services.turningAside

            // Phase 1b: Whole-minute deadlock / berth / make-way / crossing rescue.
            if (start.isWholeMinute) {
                val resolved = ops.resolveDeadlock(world, memo)
                    ?: ops.changeBerth(world, memo)
                    ?: ops.makeWayForDepot(world, memo)
                    ?: ops.settingOffToCross(world, memo)
                if (resolved != null) {
                    held.removeAll { it.trainId == resolved }
                    changed = true
                }
            }

            // Compute exact multi-second span until the next state event.
            val second = start.secondOfMinute
            var span = minOf(remaining, minute - second)
            ops.solveRuns(world)
            ops.assessSpacing(world, start, memo.directions)
            val nextEvent = ops.nextServiceEvent(world, start, memo.directions)
            if (nextEvent != null) {
                val gap = nextEvent.seconds - start.seconds
                val overflow = ((nextEvent.seconds xor start.seconds) and (nextEvent.seconds xor gap)) < 0L
                if (!overflow) span = minOf(span, gap)
            }
            val routeEnd = ops.secondsUntilARouteEnds(world, start, span, memo.directions)
            if (routeEnd != null) {
                span = routeEnd
            }
            val moves = HashMap<Long, MoveEntry>()
            if (span > 1L && (held.isNotEmpty() || ops.hasFollowingTrain(world, memo.directions))) {
                val freed = ops.secondsUntilARouteFrees(world, held, start, span, moves, memo)
                if (freed != null) span = freed
            }
            if (turningAside) {
                span = 1L
            }
            val trafficHasWaits = ops.trafficHasWaits(traffic)
            if (trafficHasWaits) {
                if (ops.trafficPlanKey(world) != trafficKey) {
                    span = 1L
                } else if (span > 1L) {
                    val changes = ops.secondsUntilTrafficChanges(world, traffic, start, span, memo.directions)
                    if (changes != null) span = changes
                }
            } else if (span > 1L && ops.trafficPlanKey(world) != trafficKey) {
                ops.clearStepTraffic(memo.directions)
                if (ops.trafficHasWaits(ops.trafficPlan(world, memo.directions))) {
                    span = 1L
                }
                ops.setStepTraffic(memo.directions, traffic)
            }

            // Phase 2: Move trains and drop held-up runs.
            val beforeTraffic = if (trafficHasWaits) ops.snapshotTrains(world) else null
            val precomputedMove = moves[span]
            if (precomputedMove != null) {
                if (ops.applyMove(world, precomputedMove)) {
                    changed = true
                }
                if (ops.dropRunsHeldUp(world, saturatingPlus(start, span), memo.directions)) {
                    changed = true
                }
            } else {
                if (ops.moveTrains(world, start, span, memo.directions)) {
                    changed = true
                }
                if (ops.dropRunsHeldUp(world, saturatingPlus(start, span), memo.directions)) {
                    changed = true
                }
            }

            // Phase 3 & 4: Advance clock, clear minute spacing, record visits and arrivals.
            ops.setClock(world, ops.clock(world).advanceBasicSteps(span))
            remaining -= span
            if (ops.clock(world).now.isWholeMinute && ops.hasSpacingAllowances(world)) {
                ops.clearSpacingAllowances(world)
            }
            ops.recordTrafficVisits(world, traffic, before = beforeTraffic)
            ops.clearStepTraffic(memo.directions)
            if (ops.recordArrivals(world)) {
                changed = true
            }

            // Exact idle minute-skip shortcut.
            if (!changed && span == minute && !trafficHasWaits) {
                val nowAfter = ops.clock(world).now
                val passengerWake: Long? = if (ops.passengerRoutingMode(world) == PaxJourneyRoutingMode.NETWORK) {
                    val levels = ops.serviceLevels(world, nowAfter)
                    if (levels != passengerLevels) {
                        0L
                    } else {
                        ops.nextLineChangeAfter(world, nowAfter)?.let { minutes(nowAfter, it) }
                    }
                } else {
                    null
                }
                val dayWake: Long? = if (
                    ops.demandDay(world) != null ||
                    ops.hasTownGrowth(world) ||
                    ops.hasRoads(world) ||
                    ops.hasAirRoutes(world)
                ) {
                    dayWakeMinutes(nowAfter)
                } else {
                    null
                }
                val wakes = listOfNotNull(
                    ops.wholeMinutesUntilNextServiceEvent(world, release != null),
                    ops.minutesUntilNextDispatch(world, memo),
                    ops.minutesUntilLineWaitsChange(world, memo),
                    passengerWake,
                    dayWake,
                )
                val wake = wakes.minOrNull()
                val maxIdle = remaining / minute
                val idle = minOf(maxIdle, wake ?: maxIdle)
                if (release != null || ops.accountsMode(world) == EconomyMode.MANAGEMENT || ops.hasFreight(world)) {
                    for (step in 0L until idle) {
                        val time = GameTime(Math.addExact(nowAfter.seconds, Math.multiplyExact(step, minute)))
                        ops.tickFreight(world, time)
                        ops.settleAccounts(world, time, memo)
                        ops.sendWaitingPassengersHome(world, time)
                        ops.sendImpatientPassengersAway(world, time)
                        val currentRelease = release
                        if (currentRelease != null) {
                            release = ops.releasePassengers(world, time, currentRelease)
                        }
                    }
                } else if (ops.hasWaitingPassengers(world)) {
                    for (step in 0L until idle) {
                        val time = GameTime(Math.addExact(nowAfter.seconds, Math.multiplyExact(step, minute)))
                        ops.sendWaitingPassengersHome(world, time)
                        ops.sendImpatientPassengersAway(world, time)
                    }
                }
                val idleSeconds = Math.multiplyExact(idle, minute)
                ops.setClock(world, ops.clock(world).advanceBasicSteps(idleSeconds))
                remaining -= idleSeconds
            }
        }

        release?.let { ops.keepRemainders(world, it) }
        if (routeKey != null) {
            if (ops.routeKey(world) == routeKey) {
                ops.keepRouteMemo(world, memo, routeKey)
            } else {
                ops.resetRouteMemo(world)
            }
        }
        if (serviceKey != null && ops.serviceKey(world) == serviceKey) {
            ops.keepServiceMemo(world, memo, serviceKey)
        }
        ops.pruneMisbuildRefunds(world, ops.clock(world).now, ops.misbuildRefundWindowSeconds(world))
        if (steps.seconds > 0L && ops.hasClosingEdges(world)) {
            ops.closeTrackTrainsHaveLeft(world)
        }
        return GameErrorOutcome.Done(Unit)
    }

    // endregion
}
