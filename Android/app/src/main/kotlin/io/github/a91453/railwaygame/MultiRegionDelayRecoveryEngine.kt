package io.github.a91453.railwaygame

/*
 * Decision 2123: Android 1:1 port of iOS decision 1488
 * (`Sources/GameCore/World/MultiRegionDelayRecoveryEngine.swift`,
 * MULTI-REGION-DELAY-RECOVERY-DISPATCH-SPEC): the dispatching engine over
 * the types of `MultiRegionDelayDispatchSpec.kt`.
 *
 * Pure and deterministic: the same inputs give the same report, field for
 * field, whatever order the trains are listed in; whole game seconds only,
 * no floating point, zero imports; no GameWorld rule calls it yet. The Python
 * model in `tools/japan-corridor/delay_recovery_audit.py` mirrors it line
 * for line.
 *
 * The line is one track in one direction, stations in order, sections
 * between them. A section keeps its order (no train passes another in it),
 * and every two trains into it leave its first station, and reach its last,
 * at least the headway apart. A station without a passing loop keeps the
 * order trains came in; at one with a loop, a slower train calling there
 * is held for the train right behind it when that train outranks it and
 * would otherwise be slowed by it in the next section.
 */

/**
 * The dispatching engine: turnaround recovery, overtake decisions, and the
 * cascade of one delay down a line through the regions of Japan.
 */
internal object MultiRegionDelayRecoveryEngine {
    /** Departure and arrival times for one train running through a section. */
    internal data class SectionDeparture(
        val departureSeconds: Long,
        val arrivalSeconds: Long,
    )

    // region Turnaround

    /**
     * What a terminal's turnaround does with an arrival [arrivalDelaySeconds]
     * late: it swallows `min(delay, max(0, scheduled - minimum))`, and the
     * rest is what the train running back leaves late by. An early arrival
     * counts as on time; nothing is ever negative.
     */
    fun computeTurnaroundRecovery(
        arrivalDelaySeconds: Long,
        policy: TurnaroundPolicy,
    ): TurnaroundRecovery {
        val delay = maxOf(0L, arrivalDelaySeconds)
        val slack = policy.slackSeconds
        val absorbed = minOf(delay, slack)
        return TurnaroundRecovery(
            arrivalDelaySeconds = delay,
            slackSeconds = slack,
            absorbedSeconds = absorbed,
            propagatedReturnDelaySeconds = delay - absorbed,
            returnTrainID = policy.returnTrainID,
        )
    }

    // endregion

    // region Overtakes

    /**
     * When [train] leaves the station into a section [section] left, and when
     * it reaches the next station: no earlier than it is ready, nor than the
     * headway after the last train in; it runs no faster than its shortest
     * running time, arrives no earlier than its timetable, and no earlier
     * than the headway after the last train out.
     */
    internal fun departure(
        train: DispatchTrainState,
        section: SectionClearance,
        minHeadwaySeconds: Long,
    ): SectionDeparture {
        var departure = train.readySeconds
        section.lastDepartureSeconds?.let { last ->
            departure = maxOf(departure, last + minHeadwaySeconds)
        }
        var arrival = maxOf(train.scheduledArrivalAtNextSeconds, departure + train.minimumRunSecondsToNext)
        section.lastArrivalSeconds?.let { last ->
            arrival = maxOf(arrival, last + minHeadwaySeconds)
        }
        return SectionDeparture(departureSeconds = departure, arrivalSeconds = arrival)
    }

    /**
     * Whether to hold [ahead], at [station], so [behind] (next in line for
     * the section after it) leaves first; `null` when not.
     *
     * Held only when the station has a passing loop, [ahead] calls there,
     * [behind]'s tier strictly outranks [ahead]'s, and [behind] would reach
     * the next station earlier by going first than by following [ahead].
     * The held train then leaves no earlier than [clearanceSeconds] after
     * [behind] (and the headway after it, whichever is later).
     */
    fun evaluateOvertake(
        ahead: DispatchTrainState,
        behind: DispatchTrainState,
        station: CorridorDispatchStation,
        clearanceSeconds: Long = DelayDispatchDefaults.OVERTAKE_CLEARANCE_SECONDS,
        minHeadwaySeconds: Long = DelayDispatchDefaults.SHINKANSEN_STANDARD_HEADWAY_SECONDS,
        section: SectionClearance = SectionClearance.FREE,
    ): OvertakeDecision? {
        if (!station.passingCapability.allowsOvertake ||
            !ahead.canWaitHere ||
            !behind.tier.outranks(ahead.tier) ||
            ahead.trainID == behind.trainID
        ) {
            return null
        }
        val following = departure(train = ahead, section = section, minHeadwaySeconds = minHeadwaySeconds)
        val behindFollowing = departure(
            train = behind,
            section = SectionClearance(
                lastDepartureSeconds = following.departureSeconds,
                lastArrivalSeconds = following.arrivalSeconds,
            ),
            minHeadwaySeconds = minHeadwaySeconds,
        )
        val behindFirst = departure(train = behind, section = section, minHeadwaySeconds = minHeadwaySeconds)
        if (behindFirst.arrivalSeconds >= behindFollowing.arrivalSeconds) return null
        val held = ahead.copy(
            readySeconds = maxOf(ahead.readySeconds, behindFirst.departureSeconds + clearanceSeconds),
        )
        val heldAfter = departure(
            train = held,
            section = SectionClearance(
                lastDepartureSeconds = behindFirst.departureSeconds,
                lastArrivalSeconds = behindFirst.arrivalSeconds,
            ),
            minHeadwaySeconds = minHeadwaySeconds,
        )
        return OvertakeDecision(
            stationID = station.id,
            heldTrainID = ahead.trainID,
            heldTier = ahead.tier,
            overtakingTrainID = behind.trainID,
            overtakingTier = behind.tier,
            overtakingDepartureSeconds = behindFirst.departureSeconds,
            overtakingArrivalAtNextSeconds = behindFirst.arrivalSeconds,
            heldEarliestDepartureSeconds = held.readySeconds,
            heldExtraDelaySeconds = heldAfter.departureSeconds - following.departureSeconds,
            overtakingSavedSeconds = behindFollowing.arrivalSeconds - behindFirst.arrivalSeconds,
            wasPlanned = behind.scheduledDepartureSeconds < ahead.scheduledDepartureSeconds,
        )
    }

    // endregion

    // region Validation

    /**
     * The first problem with the inputs, `null` when there is none: the
     * line's settings, the stations (in shape, named once, regions joined by
     * a portal of [portals] exactly where they change), the trains (in shape,
     * named once, calling at consecutive stations in order with times that
     * run forward), the delays (a train's, at a station it leaves, `1..` a
     * day, once each), and last that the timetable runs on time with no
     * delay at all.
     */
    fun validateInputs(
        stations: List<CorridorDispatchStation>,
        trains: List<ScheduledTrainLeg>,
        initialDelays: List<DelayInjection>,
        minHeadwaySeconds: Long = DelayDispatchDefaults.SHINKANSEN_STANDARD_HEADWAY_SECONDS,
        overtakeClearanceSeconds: Long = DelayDispatchDefaults.OVERTAKE_CLEARANCE_SECONDS,
        portals: List<DelayDispatchBorderPortalSpec> = DelayDispatchBorderPortalCatalog.all,
    ): DelayDispatchInputError? {
        shapeProblem(
            stations = stations,
            trains = trains,
            initialDelays = initialDelays,
            minHeadwaySeconds = minHeadwaySeconds,
            overtakeClearanceSeconds = overtakeClearanceSeconds,
            portals = portals,
        )?.let { return it }
        val onTime = run(
            stations = stations,
            trains = trains,
            initialDelays = emptyList(),
            minHeadwaySeconds = minHeadwaySeconds,
            overtakeClearanceSeconds = overtakeClearanceSeconds,
        )
        for (train in trains) {
            val outcome = onTime.outcome(train.trainID) ?: continue
            for (record in outcome.stations) {
                if (record.arrivalDelaySeconds != 0L || record.departureDelaySeconds != 0L) {
                    return DelayDispatchInputError.TimetableNotRunnable(
                        trainID = train.trainID,
                        stationID = record.stationID,
                    )
                }
            }
        }
        return null
    }

    internal fun shapeProblem(
        stations: List<CorridorDispatchStation>,
        trains: List<ScheduledTrainLeg>,
        initialDelays: List<DelayInjection>,
        minHeadwaySeconds: Long,
        overtakeClearanceSeconds: Long,
        portals: List<DelayDispatchBorderPortalSpec>,
    ): DelayDispatchInputError? {
        val limit = DelayDispatchDefaults.MAXIMUM_INTERVAL_SECONDS
        if (minHeadwaySeconds !in 1L..limit) {
            return DelayDispatchInputError.HeadwayOutOfRange(minHeadwaySeconds)
        }
        if (overtakeClearanceSeconds !in 0L..limit) {
            return DelayDispatchInputError.ClearanceOutOfRange(overtakeClearanceSeconds)
        }
        if (stations.size < 2) {
            return DelayDispatchInputError.CorridorTooShort
        }

        val stationIndex = LinkedHashMap<String, Int>(stations.size)
        for ((index, station) in stations.withIndex()) {
            if (!station.isWellFormed) {
                return DelayDispatchInputError.StationOutOfShape(stationID = station.id)
            }
            if (stationIndex.containsKey(station.id)) {
                return DelayDispatchInputError.DuplicateStationID(station.id)
            }
            stationIndex[station.id] = index
        }
        for ((index, station) in stations.withIndex()) {
            if (index + 1 >= stations.size) {
                if (station.portalToNextID != null) {
                    return DelayDispatchInputError.PortalPastLastStation(stationID = station.id)
                }
                continue
            }
            val next = stations[index + 1]
            val portalID = station.portalToNextID
            if (portalID == null) {
                if (next.regionID != station.regionID) {
                    return DelayDispatchInputError.RegionChangeWithoutPortal(stationID = station.id)
                }
                continue
            }
            val portal = DelayDispatchBorderPortalCatalog.portal(id = portalID, portals = portals)
                ?: return DelayDispatchInputError.UnknownPortal(stationID = station.id, portalID = portalID)
            if (station.regionID == next.regionID || !portal.connects(station.regionID, next.regionID)) {
                return DelayDispatchInputError.PortalDoesNotJoin(stationID = station.id, portalID = portalID)
            }
        }

        val week = DelayDispatchDefaults.MAXIMUM_TIMETABLE_SECONDS
        val trainByID = LinkedHashMap<String, ScheduledTrainLeg>(trains.size)
        for (train in trains) {
            if (!train.isWellFormed) {
                return DelayDispatchInputError.TrainOutOfShape(trainID = train.trainID)
            }
            if (trainByID.containsKey(train.trainID)) {
                return DelayDispatchInputError.DuplicateTrainID(train.trainID)
            }
            trainByID[train.trainID] = train
            var previousIndex: Int? = null
            for (call in train.calls) {
                val index = stationIndex[call.stationID]
                    ?: return DelayDispatchInputError.UnknownStation(trainID = train.trainID, stationID = call.stationID)
                if (previousIndex != null && index != previousIndex + 1) {
                    return DelayDispatchInputError.CallsNotInCorridorOrder(trainID = train.trainID)
                }
                previousIndex = index
            }
            for ((position, call) in train.calls.withIndex()) {
                val isLast = position + 1 == train.calls.size
                var inOrder = call.arrivalSeconds in 0L..week &&
                    call.departureSeconds in 0L..week &&
                    call.arrivalSeconds <= call.departureSeconds &&
                    (call.stops || call.arrivalSeconds == call.departureSeconds)
                if (isLast) {
                    inOrder = inOrder && call.recoveryAllowanceSeconds == 0L
                } else {
                    // Both ends within a week before they are subtracted.
                    val nextArrival = train.calls[position + 1].arrivalSeconds
                    inOrder = inOrder && nextArrival in 0L..week
                    if (inOrder) {
                        val run = nextArrival - call.departureSeconds
                        inOrder = run >= 1L && call.recoveryAllowanceSeconds in 0L until run
                    }
                }
                if (!inOrder) {
                    return DelayDispatchInputError.TimesOutOfOrder(trainID = train.trainID, stationID = call.stationID)
                }
            }
        }

        val seen = LinkedHashSet<InjectionKey>(initialDelays.size)
        for (injection in initialDelays) {
            val train = trainByID[injection.trainID]
                ?: return DelayDispatchInputError.UnknownInjectionTrain(trainID = injection.trainID)
            if (train.calls.dropLast(1).none { it.stationID == injection.stationID }) {
                return DelayDispatchInputError.InjectionOffRoute(trainID = injection.trainID, stationID = injection.stationID)
            }
            if (injection.extraSeconds !in 1L..DelayDispatchGameTime.SECONDS_PER_DAY) {
                return DelayDispatchInputError.InjectionOutOfRange(trainID = injection.trainID, stationID = injection.stationID)
            }
            if (!seen.add(InjectionKey(trainID = injection.trainID, stationID = injection.stationID))) {
                return DelayDispatchInputError.DuplicateInjection(trainID = injection.trainID, stationID = injection.stationID)
            }
        }
        return null
    }

    /** A train and the station it is delayed at. */
    private data class InjectionKey(
        val trainID: String,
        val stationID: String,
    )

    // endregion

    // region Cascade

    /**
     * Runs the line's timetable with [initialDelays] put on it and reports
     * every train's times, the overtakes, the delays through each portal
     * and the summary.
     *
     * With no delay every train keeps its timetable (the inputs are refused
     * otherwise), no train is passed at a station without a loop, and the
     * report is the same whatever order [trains] is in.
     *
     * @throws DelayDispatchInputError the first problem of [validateInputs].
     */
    fun simulateCorridorCascade(
        stations: List<CorridorDispatchStation>,
        trains: List<ScheduledTrainLeg>,
        initialDelays: List<DelayInjection>,
        minHeadwaySeconds: Long = DelayDispatchDefaults.SHINKANSEN_STANDARD_HEADWAY_SECONDS,
        overtakeClearanceSeconds: Long = DelayDispatchDefaults.OVERTAKE_CLEARANCE_SECONDS,
        portals: List<DelayDispatchBorderPortalSpec> = DelayDispatchBorderPortalCatalog.all,
    ): DelayCascadeReport {
        validateInputs(
            stations = stations,
            trains = trains,
            initialDelays = initialDelays,
            minHeadwaySeconds = minHeadwaySeconds,
            overtakeClearanceSeconds = overtakeClearanceSeconds,
            portals = portals,
        )?.let { throw it }
        return run(
            stations = stations,
            trains = trains,
            initialDelays = initialDelays,
            minHeadwaySeconds = minHeadwaySeconds,
            overtakeClearanceSeconds = overtakeClearanceSeconds,
        )
    }

    /** A train waiting at a station to leave down the next section. */
    private class Waiting(
        val train: Int,
        /** The order it takes its place in: when it arrived, or for a train starting here when it is ready. */
        val key: Long,
        val startsHere: Boolean,
        var state: DispatchTrainState,
    )

    /** The run itself, on inputs already checked. */
    internal fun run(
        stations: List<CorridorDispatchStation>,
        trains: List<ScheduledTrainLeg>,
        initialDelays: List<DelayInjection>,
        minHeadwaySeconds: Long,
        overtakeClearanceSeconds: Long,
    ): DelayCascadeReport {
        val stationIndex = LinkedHashMap<String, Int>(stations.size)
        for ((index, station) in stations.withIndex()) {
            stationIndex[station.id] = index
        }
        val firstStation = IntArray(trains.size) { train ->
            stationIndex[trains[train].calls[0].stationID] ?: 0
        }
        val extra = Array(trains.size) { train -> LongArray(trains[train].calls.size) }
        val trainIndex = LinkedHashMap<String, Int>(trains.size)
        for ((index, train) in trains.withIndex()) {
            trainIndex[train.trainID] = index
        }
        for (injection in initialDelays) {
            val train = trainIndex[injection.trainID] ?: continue
            val position = trains[train].calls.indexOfFirst { it.stationID == injection.stationID }
            if (position < 0) continue
            extra[train][position] += injection.extraSeconds
        }

        val arrivals = Array(trains.size) { train -> arrayOfNulls<Long>(trains[train].calls.size) }
        val departures = Array(trains.size) { train -> arrayOfNulls<Long>(trains[train].calls.size) }
        val overtakes = ArrayList<OvertakeDecision>()
        // The trains into the section after each station, in the order they went in (and so came out).
        var comingIn = ArrayList<Int>()

        for ((index, station) in stations.withIndex()) {
            val waiting = ArrayList<Waiting>()
            for (train in comingIn) {
                val position = index - firstStation[train]
                if (position + 1 >= trains[train].calls.size) continue
                val arrival = arrivals[train][position] ?: continue
                val call = trains[train].calls[position]
                val dwell = if (call.stops) {
                    minOf(station.minimumDwellSeconds, call.departureSeconds - call.arrivalSeconds)
                } else {
                    0L
                }
                val ready = maxOf(call.departureSeconds, arrival + dwell) + extra[train][position]
                waiting.add(
                    Waiting(
                        train = train,
                        key = arrival,
                        startsHere = false,
                        state = state(leg = trains[train], position = position, ready = ready),
                    ),
                )
            }
            for (train in firstStation.indices) {
                if (firstStation[train] != index) continue
                val ready = trains[train].calls[0].departureSeconds + extra[train][0]
                waiting.add(
                    Waiting(
                        train = train,
                        key = ready,
                        startsHere = true,
                        state = state(leg = trains[train], position = 0, ready = ready),
                    ),
                )
            }
            waiting.sortWith { lhs, rhs ->
                when {
                    lhs.key != rhs.key -> lhs.key.compareTo(rhs.key)
                    lhs.startsHere != rhs.startsHere -> lhs.startsHere.compareTo(rhs.startsHere)
                    else -> lhs.state.trainID.compareTo(rhs.state.trainID)
                }
            }

            val headway = maxOf(minHeadwaySeconds, station.sectionHeadwaySeconds ?: 0L)
            var section = SectionClearance.FREE
            val goingOut = ArrayList<Int>(waiting.size)
            while (waiting.isNotEmpty()) {
                val first = waiting[0]
                val decision = if (waiting.size >= 2) {
                    evaluateOvertake(
                        ahead = first.state,
                        behind = waiting[1].state,
                        station = station,
                        clearanceSeconds = overtakeClearanceSeconds,
                        minHeadwaySeconds = headway,
                        section = section,
                    )
                } else {
                    null
                }
                if (decision != null) {
                    val passing = waiting[1].train
                    val position = index - firstStation[passing]
                    departures[passing][position] = decision.overtakingDepartureSeconds
                    arrivals[passing][position + 1] = decision.overtakingArrivalAtNextSeconds
                    section = SectionClearance(
                        lastDepartureSeconds = decision.overtakingDepartureSeconds,
                        lastArrivalSeconds = decision.overtakingArrivalAtNextSeconds,
                    )
                    goingOut.add(passing)
                    waiting[0].state = waiting[0].state.copy(readySeconds = decision.heldEarliestDepartureSeconds)
                    waiting.removeAt(1)
                    overtakes.add(decision)
                    continue
                }
                val leaving = departure(train = first.state, section = section, minHeadwaySeconds = headway)
                val position = index - firstStation[first.train]
                departures[first.train][position] = leaving.departureSeconds
                arrivals[first.train][position + 1] = leaving.arrivalSeconds
                section = SectionClearance(
                    lastDepartureSeconds = leaving.departureSeconds,
                    lastArrivalSeconds = leaving.arrivalSeconds,
                )
                goingOut.add(first.train)
                waiting.removeAt(0)
            }
            comingIn = goingOut
        }

        val outcomes = ArrayList<DelayCascadeReport.TrainOutcome>(trains.size)
        for ((train, leg) in trains.withIndex()) {
            val records = ArrayList<DelayCascadeReport.StationRecord>(leg.calls.size)
            for ((position, call) in leg.calls.withIndex()) {
                val station = stations[firstStation[train] + position]
                val cameAt = if (position == 0) null else arrivals[train][position]
                val leftAt = if (position + 1 == leg.calls.size) null else departures[train][position]
                records.add(
                    DelayCascadeReport.StationRecord(
                        stationID = call.stationID,
                        regionID = station.regionID,
                        arrivalSeconds = cameAt,
                        departureSeconds = leftAt,
                        arrivalDelaySeconds = cameAt?.let { it - call.arrivalSeconds } ?: 0L,
                        departureDelaySeconds = leftAt?.let { it - call.departureSeconds } ?: 0L,
                    ),
                )
            }
            outcomes.add(outcome(leg = leg, records = records))
        }
        outcomes.sortWith { lhs, rhs ->
            val left = trains[trainIndex[lhs.trainID] ?: 0].calls[0].departureSeconds
            val right = trains[trainIndex[rhs.trainID] ?: 0].calls[0].departureSeconds
            if (left != right) left.compareTo(right) else lhs.trainID.compareTo(rhs.trainID)
        }

        val snapshots = ArrayList<PortalDelaySnapshot>()
        for ((index, station) in stations.withIndex()) {
            val portalID = station.portalToNextID ?: continue
            if (index + 1 >= stations.size) continue
            val crossing = ArrayList<PortalDelaySnapshot>()
            for ((train, leg) in trains.withIndex()) {
                val position = index - firstStation[train]
                if (position < 0 || position + 1 >= leg.calls.size) continue
                val leftAt = departures[train][position] ?: continue
                val cameAt = arrivals[train][position + 1] ?: continue
                val scheduledDeparture = leg.calls[position].departureSeconds
                val scheduledArrival = leg.calls[position + 1].arrivalSeconds
                val actual = leftAt + (cameAt - leftAt) / 2L
                val scheduled = scheduledDeparture + (scheduledArrival - scheduledDeparture) / 2L
                crossing.add(
                    PortalDelaySnapshot(
                        portalID = portalID,
                        fromRegion = station.regionID,
                        toRegion = stations[index + 1].regionID,
                        trainID = leg.trainID,
                        crossingTimeSeconds = actual,
                        scheduledCrossingTimeSeconds = scheduled,
                        delaySeconds = actual - scheduled,
                    ),
                )
            }
            crossing.sortWith { lhs, rhs ->
                if (lhs.crossingTimeSeconds != rhs.crossingTimeSeconds) {
                    lhs.crossingTimeSeconds.compareTo(rhs.crossingTimeSeconds)
                } else {
                    lhs.trainID.compareTo(rhs.trainID)
                }
            }
            snapshots.addAll(crossing)
        }

        return DelayCascadeReport(
            trains = outcomes,
            overtakes = overtakes,
            portalSnapshots = snapshots,
            summary = summary(outcomes = outcomes, overtakes = overtakes, snapshots = snapshots),
        )
    }

    /** [leg] standing at its call [position], ready at [ready]. */
    private fun state(leg: ScheduledTrainLeg, position: Int, ready: Long): DispatchTrainState {
        val call = leg.calls[position]
        val next = leg.calls[position + 1]
        return DispatchTrainState(
            trainID = leg.trainID,
            tier = leg.tier,
            readySeconds = ready,
            scheduledDepartureSeconds = call.departureSeconds,
            canWaitHere = call.stops,
            minimumRunSecondsToNext = next.arrivalSeconds - call.departureSeconds - call.recoveryAllowanceSeconds,
            scheduledArrivalAtNextSeconds = next.arrivalSeconds,
        )
    }

    /**
     * A train's outcome from its records: the most it was late, where it was
     * on time again for good, and its turnaround.
     *
     * The station it recovered at: after the last station where it was late
     * at all (arriving or leaving), the next one; or that station itself
     * when it arrived late there but left on time.
     */
    private fun outcome(
        leg: ScheduledTrainLeg,
        records: List<DelayCascadeReport.StationRecord>,
    ): DelayCascadeReport.TrainOutcome {
        val worst = records.maxOfOrNull { maxOf(it.arrivalDelaySeconds, it.departureDelaySeconds) } ?: 0L
        val terminal = records.lastOrNull()?.arrivalDelaySeconds ?: 0L
        var recovery: Int? = null
        val lastLate = records.indexOfLast { it.arrivalDelaySeconds > 0L || it.delaySeconds > 0L }
        if (lastLate >= 0) {
            if (records[lastLate].delaySeconds == 0L) {
                recovery = lastLate
            } else if (lastLate + 1 < records.size) {
                recovery = lastLate + 1
            }
        }
        val recovered = recovery?.let { records[it] }
        return DelayCascadeReport.TrainOutcome(
            trainID = leg.trainID,
            tier = leg.tier,
            stations = records,
            maximumDelaySeconds = worst,
            terminalDelaySeconds = terminal,
            recoveryStationID = recovered?.stationID,
            recoveredAtSeconds = recovered?.let { it.departureSeconds ?: it.arrivalSeconds },
            turnaround = leg.turnaround?.let { computeTurnaroundRecovery(arrivalDelaySeconds = terminal, policy = it) },
        )
    }

    private fun summary(
        outcomes: List<DelayCascadeReport.TrainOutcome>,
        overtakes: List<OvertakeDecision>,
        snapshots: List<PortalDelaySnapshot>,
    ): DelayCascadeReport.Summary = DelayCascadeReport.Summary(
        maximumDelaySeconds = outcomes.maxOfOrNull { it.maximumDelaySeconds } ?: 0L,
        affectedTrainCount = outcomes.count { it.wasDelayed },
        unrecoveredTrainCount = outcomes.count { it.terminalDelaySeconds > 0L },
        totalTerminalDelaySeconds = outcomes.sumOf { it.terminalDelaySeconds },
        totalAbsorbedSeconds = outcomes.sumOf { it.turnaround?.absorbedSeconds ?: 0L },
        totalPropagatedReturnDelaySeconds = outcomes.sumOf { it.turnaround?.propagatedReturnDelaySeconds ?: 0L },
        crossRegionSpilloverSeconds = snapshots.sumOf { it.delaySeconds },
        unplannedOvertakeCount = overtakes.count { !it.wasPlanned },
    )
}
