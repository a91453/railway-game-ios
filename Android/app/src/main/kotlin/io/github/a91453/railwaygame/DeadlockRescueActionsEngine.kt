package io.github.a91453.railwaygame

/*
 * Decision 2184 (Android 1:1 port of `DeadlockRescueList.swift` and all 13
 * remaining step engines in `Sources/GameCore/Railway/DeadlockRescue/`,
 * decisions 58, 255, 556, 571, 577, 740, 808, 816, 910, 1363, 1674, 1911):
 *
 * 1.  `DeadlockRescueList.swift` (all 15 rows sorted by ascending `order`)
 * 2.  `ServiceTakingAnyListedPlatform.swift` (order 100, decision 740)
 * 3.  `ServiceSettingOffForAPassingPlace.swift` (order 200, decision 58)
 * 4.  `SpareSteppingAside.swift` (order 400, decision 58)
 * 5.  `ServiceTurningBackShort.swift` (order 500, decision 255)
 * 6.  `ServiceTakingAFreeBerthAgainstTheWay.swift` (order 600, decision 571)
 * 7.  `StandingAsideServiceTakingAFreeBerth.swift` (order 700, decision 556)
 * 8.  `DepartureIgnoringFollowerClaims.swift` (order 800, decision 577)
 * 9.  `RunTrainPutOnItsRun.swift` (order 900, decision 556)
 * 10. `RunTrainEmptyToDepot.swift` (order 1000, decision 556)
 * 11. `RunTrainEmptyToALoop.swift` (order 1050, decision 1674)
 * 12. `ServiceStandingAsideAnyWay.swift` (order 1100, decision 556)
 * 13. `TrainClearingADepotRun.swift` (order 1200, decision 808)
 * 14. `RunTrainLeavingAFullEnd.swift` (order 1300, decision 816)
 *
 * Composes with decision 2153's [DeadlockRescueEngine] (step 300 guard
 * `onlyWithAServiceDueOrASpare` and `DeadlockResRescue` pipeline types) and
 * [FollowingServiceChangingBerthEngine] (step 650).
 *
 * GameCore stays the only authority for a running game. Pure immutable value
 * transformations and exact 64-bit integer arithmetic only (zero floats, zero
 * locale/JDK-drifting APIs). Change iOS first: tests lock all 15 Swift files.
 */

/** Departure accounting event emitted by `serve(departureOf:from:distance:)`. */
internal data class DeadlockActServedDeparture(
    val trainId: Long,
    val fromStop: Int,
    val distance: Long?,
)

/** Due run returned by `dueRun(of:on:memo:)` (`RunTrainPutOnItsRun.swift`). */
internal data class DeadlockActDueRun(
    val run: Int,
    val day: Long,
    val timetable: List<EmptyRunPlatScheduledStop>,
)

/** Depot or end-of-line empty run returned by `depotRunClearing` / `runTrainToAnotherEnd`. */
internal data class DeadlockActDepotTrip<out Trip>(
    val index: Int,
    val line: DeadlockDetLine,
    val trip: Trip,
)

/** Result of `emptyRunSettingOffForALoop(_:of:from:memo:)`. */
internal data class DeadlockActLoopResult(
    val world: DeadlockDetWorld,
    val sent: Boolean,
)

/** Pure result of running one deadlock rescue action or the full rescue pipeline. */
internal data class DeadlockActResult(
    val world: DeadlockDetWorld,
    val trainId: Long?,
    val servedDeparture: DeadlockActServedDeparture? = null,
    val loggedArrivalIndex: Int? = null,
    val retimedRunningTripIndex: Int? = null,
)

/**
 * Callbacks needed by the deadlock rescue steps in addition to
 * [DeadlockDetContext].
 */
internal interface DeadlockActContext<Memo, DispatchMemo, Plan, Holders, Blocked, Cover, Envelopes, Trip> :
    DeadlockDetContext<Memo, DispatchMemo, Plan, Holders, Blocked, Cover, Envelopes, Trip> {

    fun reservingIgnoringFollowerClaims(
        world: DeadlockDetWorld,
        candidate: DeadlockDetTrain,
        followers: Set<Long>,
        memo: Memo,
    ): DeadlockDetReserving?

    fun takingAnyDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Memo): DeadlockDetReserving

    fun turnOwed(world: DeadlockDetWorld, granted: DeadlockDetTrain, memo: Memo): Long?

    fun counterflowRoute(
        world: DeadlockDetWorld,
        candidate: DeadlockDetTrain,
        toStation: Long,
        avoiding: Blocked,
    ): EmptyRunPlatPath?

    fun dueRun(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Memo): DeadlockActDueRun?

    fun emptyRun(world: DeadlockDetWorld, line: DeadlockDetLine, train: DeadlockDetTrain, to: List<Long>): Trip?

    fun depotHasRoom(world: DeadlockDetWorld, depot: Long, train: DeadlockDetTrain): Boolean

    fun tripTimetable(trip: Trip, stops: List<Long>, sentOutAt: GameTime): List<EmptyRunPlatScheduledStop>?

    fun emptyRunSettingOffForALoop(
        world: DeadlockDetWorld,
        index: Int,
        line: DeadlockDetLine,
        from: Long,
        dispatchMemo: DispatchMemo,
    ): DeadlockActLoopResult

    fun depotRunClearing(world: DeadlockDetWorld, dispatchMemo: DispatchMemo): DeadlockActDepotTrip<Trip>?

    fun runTrainToAnotherEnd(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DispatchMemo,
    ): DeadlockActDepotTrip<Trip>?

    /** Step 650 hook (`FollowingServiceChangingBerth.swift`, decision 1363). */
    fun followingServiceChangingBerth(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DispatchMemo,
    ): DeadlockActResult = DeadlockActResult(world, null)

    /** `anyTrainMayBeSentOut(memo:)` guard for `resolveDeadlock(memo:)`. */
    fun anyTrainMayBeSentOut(world: DeadlockDetWorld, dispatchMemo: DispatchMemo): Boolean = false

    /**
     * Pure version of `GameWorld.setOff(_:as:)`: preserves `trafficVisits` and
     * replaces `trains[index]`. May be overridden to also apply switch-throw
     * delay or trip logging.
     */
    fun setOff(world: DeadlockDetWorld, index: Int, train: DeadlockDetTrain): DeadlockDetWorld {
        val updated = world.trains.toMutableList()
        updated[index] = train.copy(trafficVisits = world.trains[index].trafficVisits)
        return world.copy(trains = updated)
    }
}

/** One entry of [DeadlockRescueActionsEngine.deadlockRescues], capturing [DeadlockActResult]. */
internal sealed interface DeadlockActStep<DM> {
    data class Rescue<DM>(
        val run: (
            world: DeadlockDetWorld,
            stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
            dispatchMemo: DM,
        ) -> DeadlockActResult,
    ) : DeadlockActStep<DM>

    data class GoesOnOnlyIf<DM>(
        val check: (
            world: DeadlockDetWorld,
            stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
            serviceDue: Boolean,
        ) -> Boolean,
    ) : DeadlockActStep<DM>
}

/** One row of `DeadlockRescueList.swift` bound to [DeadlockDetWorld]. */
internal data class DeadlockActRescueRow<DM>(
    val order: Int,
    val decision: Int,
    val name: String,
    val step: DeadlockActStep<DM>,
)

/** All 13 deadlock rescue actions and the complete 15-row `DeadlockRescueList` pipeline. */
internal object DeadlockRescueActionsEngine {
    /**
     * Step 100 (`ServiceTakingAnyListedPlatform.swift`, decision 740): a
     * service whose leg's platform list keeps it in the deadlock takes any
     * platform it can when no turn is owed.
     */
    fun <M, DM, P, H, B, C, E, T> serviceTakingAnyListedPlatform(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            if (context.listedDepartures(world, request.candidate, dirMemo) == null) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val waiting = world.trains[index].execution as? EmptyRunPlatExecution.WaitingAtStop ?: continue
            val granted = (context.takingAnyDeparture(world, request.candidate, dirMemo) as? DeadlockDetReserving.Granted)?.train
                ?: continue
            if (context.turnOwed(world, granted, dirMemo) != null) continue
            val nextWorld = context.setOff(world, index, granted)
            return DeadlockActResult(
                world = nextWorld,
                trainId = id,
                servedDeparture = DeadlockActServedDeparture(id, waiting.stop, nextWorld.routeLength(granted)),
            )
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 200 (`ServiceSettingOffForAPassingPlace.swift`, decision 58): the
     * first service in ID order with a passing place freeing another train of
     * [stuck] sets off for it as fast as it can.
     */
    fun <M, DM, P, H, B, C, E, T> serviceSettingOffForAPassingPlace(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0 || world.trains[index].execution == null) continue
            val passing = DeadlockDetectionEngine.passingPlace(world, request.candidate, stuck, anyWay = false, dirMemo, context)
                ?: continue
            var aside = request.candidate
            if (passing.reverses) {
                val place = aside.placement
                if (place != null) {
                    val reverse = world.network.turnedRound(place)
                    aside = aside.copy(position = reverse.position, trailEdges = reverse.trailEdges)
                }
            }
            aside = aside.withFollow(passing.path)
            val fastest = context.fastestRun(world, aside, passing.path.distance)
            if (aside.times != null) {
                aside = aside.copy(times = aside.times.copy(run = fastest))
            }
            val granted = (context.reserving(world, aside, following = false, dirMemo) as? DeadlockDetReserving.Granted)?.train
                ?: continue
            val left = (world.trains[index].execution as? EmptyRunPlatExecution.WaitingAtStop)?.stop
            val nextWorld = context.setOff(world, index, granted)
            return DeadlockActResult(
                world = nextWorld,
                trainId = id,
                servedDeparture = left?.let { DeadlockActServedDeparture(id, it, passing.distance) },
            )
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 300 guard (`DeadlockRescueList.swift`, decision 58): continue past
     * step 300 only if a service is due / at a passing place or [stuck] holds a
     * train without a service.
     */
    fun onlyWithAServiceDueOrASpare(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        serviceDue: Boolean,
    ): Boolean = serviceDue || stuck.keys.any { world.train(it)?.execution == null }

    /**
     * Step 400 (`SpareSteppingAside.swift`, decision 58): a line's spare
     * holding track of [stuck] steps aside to a berth freeing one of them.
     */
    fun <M, DM, P, H, B, C, E, T> spareSteppingAside(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val dirMemo = context.directionsOf(dispatchMemo)
        val aside = DeadlockDetectionEngine.spareStandingAside(world, stuck, dirMemo, context)
            ?: return DeadlockActResult(world, null)
        val index = world.trains.indexOfFirst { it.id == aside.id }
        if (index < 0) return DeadlockActResult(world, null)
        val updated = world.trains.toMutableList()
        val isStandingAside = world.assignedLine(aside.id)?.hasRuns != true
        updated[index] = aside.copy(isStandingAside = isStandingAside)
        return DeadlockActResult(world.copy(trains = updated), aside.id)
    }

    /**
     * Step 500 (`ServiceTurningBackShort.swift`, decision 255): a due waiting
     * service turns back short at its stop, retiming its running trip log.
     */
    fun <M, DM, P, H, B, C, E, T> serviceTurningBackShort(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        for (id in stuck.keys.sorted()) {
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val current = world.trains[index]
            if (current.execution !is EmptyRunPlatExecution.WaitingAtStop) continue
            val due = DeadlockDetectionEngine.departureDue(current) ?: continue
            if (due > world.now) continue
            val turned = DeadlockDetectionEngine.shortTurn(world, current, stuck, context) ?: continue
            if (turned.execution !is EmptyRunPlatExecution.WaitingAtStop) continue
            val nextWorld = context.setOff(world, index, turned)
            return DeadlockActResult(
                world = nextWorld,
                trainId = id,
                retimedRunningTripIndex = index,
            )
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 600 (`ServiceTakingAFreeBerthAgainstTheWay.swift`, decision 571):
     * a due waiting service takes a free berth of its next call against the
     * planned way, whole.
     */
    fun <M, DM, P, H, B, C, E, T> serviceTakingAFreeBerthAgainstTheWay(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val current = world.trains[index]
            val waiting = current.execution as? EmptyRunPlatExecution.WaitingAtStop ?: continue
            val due = DeadlockDetectionEngine.departureDue(current) ?: continue
            if (due > world.now) continue
            val candExec = request.candidate.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            val blocked = context.blockedTrack(world, id, null, context.trackHolders(world, dirMemo))
            val way = context.counterflowRoute(
                world,
                request.candidate,
                request.candidate.timetable[candExec.stop].station,
                blocked,
            ) ?: continue
            val rerouted = context.rerouted(world, request.candidate, way, candExec.stop, candExec.cycle)
            val granted = (context.reserving(world, rerouted, following = false, dirMemo) as? DeadlockDetReserving.Granted)?.train
                ?: continue
            val nextWorld = context.setOff(world, index, granted)
            return DeadlockActResult(
                world = nextWorld,
                trainId = id,
                servedDeparture = DeadlockActServedDeparture(id, waiting.stop, way.distance),
            )
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 700 (`StandingAsideServiceTakingAFreeBerth.swift`, decision 556): a
     * service of a line with runs standing at a passing place takes a free
     * berth of its call against the planned way, whole.
     */
    fun <M, DM, P, H, B, C, E, T> standingAsideServiceTakingAFreeBerth(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            if (!DeadlockDetectionEngine.isAtPassingPlace(world, world.trains[index])) continue
            if (world.assignedLine(id)?.hasRuns != true) continue
            val candExec = request.candidate.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            val blocked = context.blockedTrack(world, id, null, context.trackHolders(world, dirMemo))
            val way = context.counterflowRoute(
                world,
                request.candidate,
                request.candidate.timetable[candExec.stop].station,
                blocked,
            ) ?: continue
            val rerouted = context.rerouted(world, request.candidate, way, candExec.stop, candExec.cycle)
            val granted = (context.reserving(world, rerouted, following = false, dirMemo) as? DeadlockDetReserving.Granted)?.train
                ?: continue
            val nextWorld = context.setOff(world, index, granted)
            return DeadlockActResult(world = nextWorld, trainId = id)
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 800 (`DepartureIgnoringFollowerClaims.swift`, decision 577): a due
     * waiting service takes its route whole ignoring claims of followers in
     * [stuck].
     */
    fun <M, DM, P, H, B, C, E, T> departureIgnoringFollowerClaims(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val followers = stuck.filterValues { !it.departs }.keys
        if (followers.isEmpty()) return DeadlockActResult(world, null)
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val current = world.trains[index]
            val waiting = current.execution as? EmptyRunPlatExecution.WaitingAtStop ?: continue
            val due = DeadlockDetectionEngine.departureDue(current) ?: continue
            if (due > world.now) continue
            if (request.candidate.execution !is EmptyRunPlatExecution.TravellingToStop) continue
            val granted = (
                context.reservingIgnoringFollowerClaims(world, request.candidate, followers, dirMemo)
                    as? DeadlockDetReserving.Granted
                )?.train ?: continue
            val nextWorld = context.setOff(world, index, granted)
            return DeadlockActResult(
                world = nextWorld,
                trainId = id,
                servedDeparture = DeadlockActServedDeparture(id, waiting.stop, nextWorld.routeLength(granted)),
            )
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 900 (`RunTrainPutOnItsRun.swift`, decision 556): puts a train
     * between runs onto its due run when its first leg can either take a
     * counterflow berth or depart ignoring follower claims.
     */
    fun <M, DM, P, H, B, C, E, T> runTrainPutOnItsRun(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val followers = stuck.filterValues { !it.departs }.keys
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0 || world.trains[index].execution != null) continue
            val lineIndex = world.assignedLineIndex(id) ?: continue
            val line = world.lines[lineIndex]
            if (!line.hasRuns) continue
            val due = context.dueRun(world, world.trains[index], line, dirMemo) ?: continue
            val candExec = request.candidate.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            val blocked = context.blockedTrack(world, id, null, context.trackHolders(world, dirMemo))
            val way = context.counterflowRoute(
                world,
                request.candidate,
                request.candidate.timetable[candExec.stop].station,
                blocked,
            )
            var goes = false
            if (
                way != null &&
                context.reserving(
                    world,
                    context.rerouted(world, request.candidate, way, candExec.stop, candExec.cycle),
                    following = false,
                    dirMemo,
                ) is DeadlockDetReserving.Granted
            ) {
                goes = true
            } else if (
                followers.isNotEmpty() &&
                context.reservingIgnoringFollowerClaims(world, request.candidate, followers, dirMemo)
                    is DeadlockDetReserving.Granted
            ) {
                goes = true
            }
            if (!goes) continue
            val updatedTrains = world.trains.toMutableList()
            updatedTrains[index] = world.trains[index].copy(
                trafficVisits = emptyList(),
                timetable = due.timetable,
                timetablePeriod = null,
                execution = EmptyRunPlatExecution.WaitingAtStop(0, cycle = 0L),
                isStandingAside = false,
                times = ServiceDwellTimes(arrival = world.now),
            )
            val updatedLines = world.lines.toMutableList()
            val updatedRunDays = line.runDays.toMutableList()
            updatedRunDays[due.run] = due.day
            updatedLines[lineIndex] = line.copy(runDays = updatedRunDays)
            return DeadlockActResult(
                world = world.copy(trains = updatedTrains, lines = updatedLines),
                trainId = id,
                loggedArrivalIndex = index,
            )
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 1000 (`RunTrainEmptyToDepot.swift`, decision 556 & decision 1601):
     * a train between runs outside its depots whose station another deadlocked
     * train calls at or passes over runs empty into the first depot with room.
     */
    fun <M, DM, P, H, B, C, E, T> runTrainEmptyToDepot(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0 || world.trains[index].execution != null) continue
            val line = world.assignedLine(id) ?: continue
            if (!line.hasRuns || line.depots.isEmpty()) continue
            if (world.isInDepot(world.trains[index], line)) continue
            val standing = world.stationsStoppedAt(id).toHashSet()
            val berth = world.trains[index].position?.traversal?.edge
            val blocksPeer = stuck.entries.any { (otherId, otherReq) ->
                otherId != id && (
                    otherReq.candidate.timetable.drop(1).any { it.station in standing } ||
                        emptyRunPassesOver(otherReq.candidate, berth)
                    )
            }
            if (!blocksPeer) continue
            for (depot in line.depots) {
                val trip = context.emptyRun(world, line, world.trains[index], listOf(depot)) ?: continue
                if (!context.depotHasRoom(world, depot, world.trains[index])) continue
                val leaving = context.firstDeparture(world, world.trains[index], trip, line.stops) ?: continue
                if (context.reservingDeparture(world, leaving, dirMemo) !is DeadlockDetReserving.Granted) continue
                val timetable = context.tripTimetable(trip, line.stops, world.now) ?: continue
                val updatedTrains = world.trains.toMutableList()
                updatedTrains[index] = world.trains[index].copy(
                    trafficVisits = emptyList(),
                    timetable = timetable,
                    timetablePeriod = null,
                    execution = EmptyRunPlatExecution.WaitingAtStop(0, cycle = 0L),
                    isDeadheading = true,
                    isStandingAside = false,
                    times = ServiceDwellTimes(arrival = world.now),
                )
                return DeadlockActResult(
                    world = world.copy(trains = updatedTrains),
                    trainId = id,
                    loggedArrivalIndex = index,
                )
            }
        }
        return DeadlockActResult(world, null)
    }

    /** `GameWorld.emptyRun(_:passesOver:)` (`RunTrainEmptyToDepot.swift`, decision 1601). */
    fun emptyRunPassesOver(candidate: DeadlockDetTrain, berth: Long?): Boolean {
        if (!candidate.isDeadheading || berth == null) return false
        val start = candidate.movementCursor
        if (start >= candidate.movementEdges.size) return false
        return candidate.movementEdges.subList(maxOf(0, start), candidate.movementEdges.size).contains(berth)
    }

    /**
     * Step 1050 (`RunTrainEmptyToALoop.swift`, decision 1674 & decision 1911):
     * a train without a service of a line with runs and depots fouling a
     * deadlocked train sets off empty for a passing loop on its way to depot.
     */
    fun <M, DM, P, H, B, C, E, T> runTrainEmptyToALoop(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        if (!world.isTrafficControlEnabled) return DeadlockActResult(world, null)
        for (index in world.trains.indices) {
            val train = world.trains[index]
            if (train.execution != null || train.position == null || train.movementRate <= 0L) continue
            val line = world.assignedLine(train.id) ?: continue
            if (!line.hasRuns || line.depots.isEmpty()) continue
            val here = world.stationsStoppedAt(train.id).firstOrNull() ?: continue
            val own = context.held(world, train)
            val foulsStuck = stuck.entries.any { (otherId, otherReq) ->
                otherId != train.id && context.fouls(world, own, context.routeEnvelopeResources(world, otherReq.candidate))
            }
            if (!foulsStuck) continue
            val loopRes = context.emptyRunSettingOffForALoop(world, index, line, here, dispatchMemo)
            if (loopRes.sent) {
                return DeadlockActResult(world = loopRes.world, trainId = train.id)
            }
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 1100 (`ServiceStandingAsideAnyWay.swift`, decision 556): a service
     * of a line with runs sets off for any passing place (`anyWay = true`)
     * freeing another train of [stuck].
     */
    fun <M, DM, P, H, B, C, E, T> serviceStandingAsideAnyWay(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val dirMemo = context.directionsOf(dispatchMemo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || !request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0 || world.trains[index].execution == null) continue
            if (world.assignedLine(id)?.hasRuns != true) continue
            val passing = DeadlockDetectionEngine.passingPlace(world, request.candidate, stuck, anyWay = true, dirMemo, context)
                ?: continue
            var aside = request.candidate
            if (passing.reverses) {
                val place = aside.placement
                if (place != null) {
                    val reverse = world.network.turnedRound(place)
                    aside = aside.copy(position = reverse.position, trailEdges = reverse.trailEdges)
                }
            }
            aside = aside.withFollow(passing.path)
            val fastest = context.fastestRun(world, aside, passing.path.distance)
            if (aside.times != null) {
                aside = aside.copy(times = aside.times.copy(run = fastest))
            }
            val granted = (context.reserving(world, aside, following = false, dirMemo) as? DeadlockDetReserving.Granted)?.train
                ?: continue
            val left = (world.trains[index].execution as? EmptyRunPlatExecution.WaitingAtStop)?.stop
            val nextWorld = context.setOff(world, index, granted)
            return DeadlockActResult(
                world = nextWorld,
                trainId = id,
                servedDeparture = left?.let { DeadlockActServedDeparture(id, it, passing.distance) },
            )
        }
        return DeadlockActResult(world, null)
    }

    /**
     * Step 1200 (`TrainClearingADepotRun.swift`, decision 808): a train
     * between runs not in [stuck] that holds track of an empty depot run runs
     * empty into a depot itself.
     */
    fun <M, DM, P, H, B, C, E, T> trainClearingADepotRun(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        if (stuck.isEmpty()) return DeadlockActResult(world, null)
        val clearing = context.depotRunClearing(world, dispatchMemo) ?: return DeadlockActResult(world, null)
        val train = world.trains[clearing.index]
        if (train.id in stuck) return DeadlockActResult(world, null)
        val timetable = context.tripTimetable(clearing.trip, clearing.line.stops, world.now)
            ?: return DeadlockActResult(world, null)
        val updatedTrains = world.trains.toMutableList()
        updatedTrains[clearing.index] = train.copy(
            trafficVisits = emptyList(),
            timetable = timetable,
            timetablePeriod = null,
            execution = EmptyRunPlatExecution.WaitingAtStop(0, cycle = 0L),
            isDeadheading = true,
            isStandingAside = false,
            times = ServiceDwellTimes(arrival = world.now),
        )
        return DeadlockActResult(
            world = world.copy(trains = updatedTrains),
            trainId = train.id,
            loggedArrivalIndex = clearing.index,
        )
    }

    /**
     * Step 1300 (`RunTrainLeavingAFullEnd.swift`, decision 816 & decision
     * 1911): a train between runs on a line without a depot with room runs
     * empty to another stop of its line with a free berth.
     */
    fun <M, DM, P, H, B, C, E, T> runTrainLeavingAFullEnd(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        val moved = context.runTrainToAnotherEnd(world, stuck, dispatchMemo) ?: return DeadlockActResult(world, null)
        val timetable = context.tripTimetable(moved.trip, moved.line.stops, world.now)
            ?: return DeadlockActResult(world, null)
        val train = world.trains[moved.index]
        val updatedTrains = world.trains.toMutableList()
        updatedTrains[moved.index] = train.copy(
            trafficVisits = emptyList(),
            timetable = timetable,
            timetablePeriod = null,
            execution = EmptyRunPlatExecution.WaitingAtStop(0, cycle = 0L),
            isDeadheading = true,
            isStandingAside = false,
            times = ServiceDwellTimes(arrival = world.now),
        )
        return DeadlockActResult(
            world = world.copy(trains = updatedTrains),
            trainId = train.id,
            loggedArrivalIndex = moved.index,
        )
    }

    /**
     * Complete 15-row rescue list matching `GameWorld.deadlockRescues`
     * (`DeadlockRescueList.swift`), declared in source order and sorted by
     * ascending `order`.
     */
    fun <M, DM, P, H, B, C, E, T> deadlockRescues(
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): List<DeadlockActRescueRow<DM>> = listOf<DeadlockActRescueRow<DM>>(
        DeadlockActRescueRow(
            order = 100,
            decision = 740,
            name = "serviceTakingAnyListedPlatform",
            step = DeadlockActStep.Rescue { w, s, dm -> serviceTakingAnyListedPlatform(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 200,
            decision = 58,
            name = "serviceSettingOffForAPassingPlace",
            step = DeadlockActStep.Rescue { w, s, dm -> serviceSettingOffForAPassingPlace(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 300,
            decision = 58,
            name = "onlyWithAServiceDueOrASpare",
            step = DeadlockActStep.GoesOnOnlyIf { w, s, serviceDue -> onlyWithAServiceDueOrASpare(w, s, serviceDue) },
        ),
        DeadlockActRescueRow(
            order = 400,
            decision = 58,
            name = "spareSteppingAside",
            step = DeadlockActStep.Rescue { w, s, dm -> spareSteppingAside(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 500,
            decision = 255,
            name = "serviceTurningBackShort",
            step = DeadlockActStep.Rescue { w, s, _ -> serviceTurningBackShort(w, s, context) },
        ),
        DeadlockActRescueRow(
            order = 600,
            decision = 571,
            name = "serviceTakingAFreeBerthAgainstTheWay",
            step = DeadlockActStep.Rescue { w, s, dm -> serviceTakingAFreeBerthAgainstTheWay(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 650,
            decision = 1363,
            name = "followingServiceChangingBerth",
            step = DeadlockActStep.Rescue { w, s, dm -> context.followingServiceChangingBerth(w, s, dm) },
        ),
        DeadlockActRescueRow(
            order = 700,
            decision = 556,
            name = "standingAsideServiceTakingAFreeBerth",
            step = DeadlockActStep.Rescue { w, s, dm -> standingAsideServiceTakingAFreeBerth(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 800,
            decision = 577,
            name = "departureIgnoringFollowerClaims",
            step = DeadlockActStep.Rescue { w, s, dm -> departureIgnoringFollowerClaims(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 900,
            decision = 556,
            name = "runTrainPutOnItsRun",
            step = DeadlockActStep.Rescue { w, s, dm -> runTrainPutOnItsRun(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 1000,
            decision = 556,
            name = "runTrainEmptyToDepot",
            step = DeadlockActStep.Rescue { w, s, dm -> runTrainEmptyToDepot(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 1100,
            decision = 556,
            name = "serviceStandingAsideAnyWay",
            step = DeadlockActStep.Rescue { w, s, dm -> serviceStandingAsideAnyWay(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 1200,
            decision = 808,
            name = "trainClearingADepotRun",
            step = DeadlockActStep.Rescue { w, s, dm -> trainClearingADepotRun(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 1300,
            decision = 816,
            name = "runTrainLeavingAFullEnd",
            step = DeadlockActStep.Rescue { w, s, dm -> runTrainLeavingAFullEnd(w, s, dm, context) },
        ),
        DeadlockActRescueRow(
            order = 1050,
            decision = 1674,
            name = "runTrainEmptyToALoop",
            step = DeadlockActStep.Rescue { w, s, dm -> runTrainEmptyToALoop(w, s, dm, context) },
        ),
    ).sortedBy { it.order }

    /**
     * Runs the full 15-step `GameWorld.resolveDeadlock(memo:)` pipeline over
     * [DeadlockDetWorld] using [deadlockRescues].
     */
    fun <M, DM, P, H, B, C, E, T> resolveDeadlock(
        world: DeadlockDetWorld,
        dispatchMemo: DM,
        context: DeadlockActContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockActResult {
        if (!world.isTrafficControlEnabled) return DeadlockActResult(world, null)
        val serviceDue = world.trains.any { train ->
            if (train.execution is EmptyRunPlatExecution.WaitingAtStop) {
                val due = DeadlockDetectionEngine.departureDue(train)
                if (due != null && due <= world.now) return@any true
            }
            DeadlockDetectionEngine.isAtPassingPlace(world, train)
        }
        if (!serviceDue && !context.anyTrainMayBeSentOut(world, dispatchMemo)) return DeadlockActResult(world, null)
        val stuck = DeadlockDetectionEngine.deadlock(world, context.directionsOf(dispatchMemo), context)
        var current = world
        for (row in deadlockRescues(context)) {
            when (val step = row.step) {
                is DeadlockActStep.Rescue -> {
                    val res = step.run(current, stuck, dispatchMemo)
                    if (res.trainId != null) return res
                    current = res.world
                }
                is DeadlockActStep.GoesOnOnlyIf -> {
                    if (!step.check(current, stuck, serviceDue)) return DeadlockActResult(current, null)
                }
            }
        }
        return DeadlockActResult(current, null)
    }
}
