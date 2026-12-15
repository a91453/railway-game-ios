// Decision 1488 (MULTI-REGION-DELAY-RECOVERY-DISPATCH-SPEC): the
// dispatching engine over the types of `MultiRegionDelayDispatchSpec.swift`.
//
// Pure and deterministic: the same inputs give the same report, field for
// field, whatever order the trains are listed in; whole game seconds only,
// no floating point; no ``GameWorld`` rule calls it yet. Docs:
// `docs/decisions/1488.md`. The Python model in
// `tools/japan-corridor/delay_recovery_audit.py` mirrors it line for line.
//
// The line is one track in one direction, stations in order, sections
// between them. A section keeps its order (no train passes another in it),
// and every two trains into it leave its first station, and reach its last,
// at least the headway apart. A station without a passing loop keeps the
// order trains came in; at one with a loop, a slower train calling there
// is held for the train right behind it when that train outranks it and
// would otherwise be slowed by it in the next section.

/// The dispatching engine: turnaround recovery, overtake decisions, and the
/// cascade of one delay down a line through the regions of Japan.
public enum MultiRegionDelayRecoveryEngine {
    // MARK: Turnaround

    /// What a terminal's turnaround does with an arrival `arrivalDelaySeconds`
    /// late: it swallows `min(delay, max(0, scheduled − minimum))`, and the
    /// rest is what the train running back leaves late by. An early arrival
    /// counts as on time; nothing is ever negative.
    public static func computeTurnaroundRecovery(arrivalDelaySeconds: Int64, policy: TurnaroundPolicy) -> TurnaroundRecovery {
        let delay = max(0, arrivalDelaySeconds)
        let slack = policy.slackSeconds
        let absorbed = min(delay, slack)
        return TurnaroundRecovery(
            arrivalDelaySeconds: delay, slackSeconds: slack, absorbedSeconds: absorbed,
            propagatedReturnDelaySeconds: delay - absorbed, returnTrainID: policy.returnTrainID
        )
    }

    // MARK: Overtakes

    /// When `train` leaves the station into a section `section` left, and
    /// when it reaches the next station: no earlier than it is ready, nor
    /// than the headway after the last train in; it runs no faster than its
    /// shortest running time, arrives no earlier than its timetable, and no
    /// earlier than the headway after the last train out.
    static func departure(
        of train: DispatchTrainState, into section: SectionClearance, minHeadwaySeconds: Int64
    ) -> (departureSeconds: Int64, arrivalSeconds: Int64) {
        var departure = train.readySeconds
        if let last = section.lastDepartureSeconds { departure = max(departure, last + minHeadwaySeconds) }
        var arrival = max(train.scheduledArrivalAtNextSeconds, departure + train.minimumRunSecondsToNext)
        if let last = section.lastArrivalSeconds { arrival = max(arrival, last + minHeadwaySeconds) }
        return (departure, arrival)
    }

    /// Whether to hold `ahead`, at `station`, so `behind` (next in line
    /// for the section after it) leaves first; `nil` when not.
    ///
    /// Held only when the station has a passing loop, `ahead` calls there,
    /// `behind`'s tier strictly outranks `ahead`'s, and `behind` would reach
    /// the next station earlier by going first than by following `ahead`.
    /// The held train then leaves no earlier than `clearanceSeconds` after
    /// `behind` (and the headway after it, whichever is later).
    public static func evaluateOvertake(
        ahead: DispatchTrainState, behind: DispatchTrainState, at station: CorridorDispatchStation,
        clearanceSeconds: Int64 = DelayDispatchDefaults.overtakeClearanceSeconds,
        minHeadwaySeconds: Int64 = DelayDispatchDefaults.shinkansenStandardHeadwaySeconds,
        section: SectionClearance = .free
    ) -> OvertakeDecision? {
        guard station.passingCapability.allowsOvertake, ahead.canWaitHere, behind.tier.outranks(ahead.tier),
              ahead.trainID != behind.trainID
        else { return nil }
        let following = departure(of: ahead, into: section, minHeadwaySeconds: minHeadwaySeconds)
        let behindFollowing = departure(
            of: behind,
            into: SectionClearance(lastDepartureSeconds: following.departureSeconds, lastArrivalSeconds: following.arrivalSeconds),
            minHeadwaySeconds: minHeadwaySeconds
        )
        let behindFirst = departure(of: behind, into: section, minHeadwaySeconds: minHeadwaySeconds)
        guard behindFirst.arrivalSeconds < behindFollowing.arrivalSeconds else { return nil }
        var held = ahead
        held.readySeconds = max(ahead.readySeconds, behindFirst.departureSeconds + clearanceSeconds)
        let heldAfter = departure(
            of: held,
            into: SectionClearance(lastDepartureSeconds: behindFirst.departureSeconds, lastArrivalSeconds: behindFirst.arrivalSeconds),
            minHeadwaySeconds: minHeadwaySeconds
        )
        return OvertakeDecision(
            stationID: station.id, heldTrainID: ahead.trainID, heldTier: ahead.tier, overtakingTrainID: behind.trainID,
            overtakingTier: behind.tier, overtakingDepartureSeconds: behindFirst.departureSeconds,
            overtakingArrivalAtNextSeconds: behindFirst.arrivalSeconds, heldEarliestDepartureSeconds: held.readySeconds,
            heldExtraDelaySeconds: heldAfter.departureSeconds - following.departureSeconds,
            overtakingSavedSeconds: behindFollowing.arrivalSeconds - behindFirst.arrivalSeconds,
            wasPlanned: behind.scheduledDepartureSeconds < ahead.scheduledDepartureSeconds
        )
    }

    // MARK: Validation

    /// The first problem with the inputs, `nil` when there is none: the
    /// line's settings, the stations (in shape, named once, regions joined
    /// by a portal of `portals` exactly where they change), the trains (in
    /// shape, named once, calling at consecutive stations in order with
    /// times that run forward), the delays (a train's, at a station it
    /// leaves, `1...` a day, once each), and last that the timetable runs
    /// on time with no delay at all.
    public static func validateInputs(
        stations: [CorridorDispatchStation], trains: [ScheduledTrainLeg], initialDelays: [DelayInjection],
        minHeadwaySeconds: Int64 = DelayDispatchDefaults.shinkansenStandardHeadwaySeconds,
        overtakeClearanceSeconds: Int64 = DelayDispatchDefaults.overtakeClearanceSeconds,
        portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) -> DelayDispatchInputError? {
        if let problem = shapeProblem(
            stations: stations, trains: trains, initialDelays: initialDelays, minHeadwaySeconds: minHeadwaySeconds,
            overtakeClearanceSeconds: overtakeClearanceSeconds, portals: portals
        ) { return problem }
        let onTime = run(
            stations: stations, trains: trains, initialDelays: [], minHeadwaySeconds: minHeadwaySeconds,
            overtakeClearanceSeconds: overtakeClearanceSeconds
        )
        for train in trains {
            guard let outcome = onTime.outcome(of: train.trainID) else { continue }
            for record in outcome.stations where record.arrivalDelaySeconds != 0 || record.departureDelaySeconds != 0 {
                return .timetableNotRunnable(trainID: train.trainID, stationID: record.stationID)
            }
        }
        return nil
    }

    static func shapeProblem(
        stations: [CorridorDispatchStation], trains: [ScheduledTrainLeg], initialDelays: [DelayInjection],
        minHeadwaySeconds: Int64, overtakeClearanceSeconds: Int64, portals: [BorderPortalSpec]
    ) -> DelayDispatchInputError? {
        let limit = DelayDispatchDefaults.maximumIntervalSeconds
        guard (1...limit).contains(minHeadwaySeconds) else { return .headwayOutOfRange(minHeadwaySeconds) }
        guard (0...limit).contains(overtakeClearanceSeconds) else { return .clearanceOutOfRange(overtakeClearanceSeconds) }
        guard stations.count >= 2 else { return .corridorTooShort }

        var stationIndex: [String: Int] = [:]
        for (index, station) in stations.enumerated() {
            guard station.isWellFormed else { return .stationOutOfShape(stationID: station.id) }
            guard stationIndex[station.id] == nil else { return .duplicateStationID(station.id) }
            stationIndex[station.id] = index
        }
        for (index, station) in stations.enumerated() {
            guard index + 1 < stations.count else {
                if station.portalToNextID != nil { return .portalPastLastStation(stationID: station.id) }
                continue
            }
            let next = stations[index + 1]
            guard let portalID = station.portalToNextID else {
                if next.regionID != station.regionID { return .regionChangeWithoutPortal(stationID: station.id) }
                continue
            }
            guard let portal = BorderPortalCatalog.portal(id: portalID, in: portals) else {
                return .unknownPortal(stationID: station.id, portalID: portalID)
            }
            guard station.regionID != next.regionID, portal.connects(station.regionID, next.regionID) else {
                return .portalDoesNotJoin(stationID: station.id, portalID: portalID)
            }
        }

        let week = DelayDispatchDefaults.maximumTimetableSeconds
        var trainByID: [String: ScheduledTrainLeg] = [:]
        for train in trains {
            guard train.isWellFormed else { return .trainOutOfShape(trainID: train.trainID) }
            guard trainByID[train.trainID] == nil else { return .duplicateTrainID(train.trainID) }
            trainByID[train.trainID] = train
            var previousIndex: Int?
            for call in train.calls {
                guard let index = stationIndex[call.stationID] else {
                    return .unknownStation(trainID: train.trainID, stationID: call.stationID)
                }
                if let previousIndex, index != previousIndex + 1 { return .callsNotInCorridorOrder(trainID: train.trainID) }
                previousIndex = index
            }
            for (position, call) in train.calls.enumerated() {
                let isLast = position + 1 == train.calls.count
                var inOrder = (0...week).contains(call.arrivalSeconds) && (0...week).contains(call.departureSeconds)
                    && call.arrivalSeconds <= call.departureSeconds && (call.stops || call.arrivalSeconds == call.departureSeconds)
                if isLast {
                    inOrder = inOrder && call.recoveryAllowanceSeconds == 0
                } else {
                    // Both ends within a week before they are subtracted.
                    let nextArrival = train.calls[position + 1].arrivalSeconds
                    inOrder = inOrder && (0...week).contains(nextArrival)
                    if inOrder {
                        let run = nextArrival - call.departureSeconds
                        inOrder = run >= 1 && (0..<run).contains(call.recoveryAllowanceSeconds)
                    }
                }
                guard inOrder else { return .timesOutOfOrder(trainID: train.trainID, stationID: call.stationID) }
            }
        }

        var seen: Set<InjectionKey> = []
        for injection in initialDelays {
            guard let train = trainByID[injection.trainID] else { return .unknownInjectionTrain(trainID: injection.trainID) }
            guard train.calls.dropLast().contains(where: { $0.stationID == injection.stationID }) else {
                return .injectionOffRoute(trainID: injection.trainID, stationID: injection.stationID)
            }
            guard (1...GameTime.secondsPerDay).contains(injection.extraSeconds) else {
                return .injectionOutOfRange(trainID: injection.trainID, stationID: injection.stationID)
            }
            guard seen.insert(InjectionKey(trainID: injection.trainID, stationID: injection.stationID)).inserted else {
                return .duplicateInjection(trainID: injection.trainID, stationID: injection.stationID)
            }
        }
        return nil
    }

    /// A train and the station it is delayed at.
    private struct InjectionKey: Hashable {
        var trainID: String
        var stationID: String
    }

    // MARK: Cascade

    /// Runs the line's timetable with `initialDelays` put on it and reports
    /// every train's times, the overtakes, the delays through each portal
    /// and the summary.
    ///
    /// With no delay every train keeps its timetable (the inputs are
    /// refused otherwise), no train is passed at a station without a loop,
    /// and the report is the same whatever order `trains` is in.
    ///
    /// - Throws: ``DelayDispatchInputError``, the first problem of
    ///   ``validateInputs(stations:trains:initialDelays:minHeadwaySeconds:overtakeClearanceSeconds:portals:)``.
    public static func simulateCorridorCascade(
        stations: [CorridorDispatchStation], trains: [ScheduledTrainLeg], initialDelays: [DelayInjection],
        minHeadwaySeconds: Int64 = DelayDispatchDefaults.shinkansenStandardHeadwaySeconds,
        overtakeClearanceSeconds: Int64 = DelayDispatchDefaults.overtakeClearanceSeconds,
        portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) throws -> DelayCascadeReport {
        if let problem = validateInputs(
            stations: stations, trains: trains, initialDelays: initialDelays, minHeadwaySeconds: minHeadwaySeconds,
            overtakeClearanceSeconds: overtakeClearanceSeconds, portals: portals
        ) { throw problem }
        return run(
            stations: stations, trains: trains, initialDelays: initialDelays, minHeadwaySeconds: minHeadwaySeconds,
            overtakeClearanceSeconds: overtakeClearanceSeconds
        )
    }

    /// A train waiting at a station to leave down the next section.
    private struct Waiting {
        var train: Int
        /// The order it takes its place in: when it arrived, or for a
        /// train starting here when it is ready.
        var key: Int64
        var startsHere: Bool
        var state: DispatchTrainState
    }

    /// The run itself, on inputs already checked.
    static func run(
        stations: [CorridorDispatchStation], trains: [ScheduledTrainLeg], initialDelays: [DelayInjection],
        minHeadwaySeconds: Int64, overtakeClearanceSeconds: Int64
    ) -> DelayCascadeReport {
        var stationIndex: [String: Int] = [:]
        for (index, station) in stations.enumerated() { stationIndex[station.id] = index }
        let firstStation = trains.map { stationIndex[$0.calls[0].stationID] ?? 0 }
        var extra: [[Int64]] = trains.map { Array(repeating: 0, count: $0.calls.count) }
        var trainIndex: [String: Int] = [:]
        for (index, train) in trains.enumerated() { trainIndex[train.trainID] = index }
        for injection in initialDelays {
            guard let train = trainIndex[injection.trainID],
                  let position = trains[train].calls.firstIndex(where: { $0.stationID == injection.stationID })
            else { continue }
            extra[train][position] += injection.extraSeconds
        }

        var arrivals: [[Int64?]] = trains.map { Array(repeating: nil, count: $0.calls.count) }
        var departures: [[Int64?]] = trains.map { Array(repeating: nil, count: $0.calls.count) }
        var overtakes: [OvertakeDecision] = []
        // The trains into the section after each station, in the order they
        // went in (and so came out).
        var comingIn: [Int] = []

        for (index, station) in stations.enumerated() {
            var waiting: [Waiting] = []
            for train in comingIn {
                let position = index - firstStation[train]
                guard position + 1 < trains[train].calls.count, let arrival = arrivals[train][position] else { continue }
                let call = trains[train].calls[position]
                let dwell = call.stops ? min(station.minimumDwellSeconds, call.departureSeconds - call.arrivalSeconds) : 0
                let ready = max(call.departureSeconds, arrival + dwell) + extra[train][position]
                waiting.append(Waiting(
                    train: train, key: arrival, startsHere: false,
                    state: state(of: trains[train], at: position, ready: ready)
                ))
            }
            for (train, first) in firstStation.enumerated() where first == index {
                let ready = trains[train].calls[0].departureSeconds + extra[train][0]
                waiting.append(Waiting(train: train, key: ready, startsHere: true, state: state(of: trains[train], at: 0, ready: ready)))
            }
            waiting.sort { lhs, rhs in
                if lhs.key != rhs.key { return lhs.key < rhs.key }
                if lhs.startsHere != rhs.startsHere { return !lhs.startsHere }
                return lhs.state.trainID < rhs.state.trainID
            }

            let headway = max(minHeadwaySeconds, station.sectionHeadwaySeconds ?? 0)
            var section = SectionClearance.free
            var goingOut: [Int] = []
            while let first = waiting.first {
                if waiting.count >= 2, let decision = evaluateOvertake(
                    ahead: first.state, behind: waiting[1].state, at: station, clearanceSeconds: overtakeClearanceSeconds,
                    minHeadwaySeconds: headway, section: section
                ) {
                    let passing = waiting[1].train
                    let position = index - firstStation[passing]
                    departures[passing][position] = decision.overtakingDepartureSeconds
                    arrivals[passing][position + 1] = decision.overtakingArrivalAtNextSeconds
                    section = SectionClearance(
                        lastDepartureSeconds: decision.overtakingDepartureSeconds,
                        lastArrivalSeconds: decision.overtakingArrivalAtNextSeconds
                    )
                    goingOut.append(passing)
                    waiting[0].state.readySeconds = decision.heldEarliestDepartureSeconds
                    waiting.remove(at: 1)
                    overtakes.append(decision)
                    continue
                }
                let leaving = departure(of: first.state, into: section, minHeadwaySeconds: headway)
                let position = index - firstStation[first.train]
                departures[first.train][position] = leaving.departureSeconds
                arrivals[first.train][position + 1] = leaving.arrivalSeconds
                section = SectionClearance(lastDepartureSeconds: leaving.departureSeconds, lastArrivalSeconds: leaving.arrivalSeconds)
                goingOut.append(first.train)
                waiting.removeFirst()
            }
            comingIn = goingOut
        }

        var outcomes: [DelayCascadeReport.TrainOutcome] = []
        for (train, leg) in trains.enumerated() {
            var records: [DelayCascadeReport.StationRecord] = []
            for (position, call) in leg.calls.enumerated() {
                let station = stations[firstStation[train] + position]
                let cameAt = position == 0 ? nil : arrivals[train][position]
                let leftAt = position + 1 == leg.calls.count ? nil : departures[train][position]
                records.append(DelayCascadeReport.StationRecord(
                    stationID: call.stationID, regionID: station.regionID, arrivalSeconds: cameAt, departureSeconds: leftAt,
                    arrivalDelaySeconds: cameAt.map { $0 - call.arrivalSeconds } ?? 0,
                    departureDelaySeconds: leftAt.map { $0 - call.departureSeconds } ?? 0
                ))
            }
            outcomes.append(outcome(of: leg, records: records))
        }
        outcomes.sort { lhs, rhs in
            let left = trains[trainIndex[lhs.trainID] ?? 0].calls[0].departureSeconds
            let right = trains[trainIndex[rhs.trainID] ?? 0].calls[0].departureSeconds
            return left != right ? left < right : lhs.trainID < rhs.trainID
        }

        var snapshots: [PortalDelaySnapshot] = []
        for (index, station) in stations.enumerated() {
            guard let portalID = station.portalToNextID, index + 1 < stations.count else { continue }
            var crossing: [PortalDelaySnapshot] = []
            for (train, leg) in trains.enumerated() {
                let position = index - firstStation[train]
                guard position >= 0, position + 1 < leg.calls.count,
                      let leftAt = departures[train][position], let cameAt = arrivals[train][position + 1]
                else { continue }
                let scheduledDeparture = leg.calls[position].departureSeconds
                let scheduledArrival = leg.calls[position + 1].arrivalSeconds
                let actual = leftAt + (cameAt - leftAt) / 2
                let scheduled = scheduledDeparture + (scheduledArrival - scheduledDeparture) / 2
                crossing.append(PortalDelaySnapshot(
                    portalID: portalID, fromRegion: station.regionID, toRegion: stations[index + 1].regionID, trainID: leg.trainID,
                    crossingTimeSeconds: actual, scheduledCrossingTimeSeconds: scheduled, delaySeconds: actual - scheduled
                ))
            }
            crossing.sort { lhs, rhs in
                lhs.crossingTimeSeconds != rhs.crossingTimeSeconds
                    ? lhs.crossingTimeSeconds < rhs.crossingTimeSeconds : lhs.trainID < rhs.trainID
            }
            snapshots += crossing
        }

        return DelayCascadeReport(
            trains: outcomes, overtakes: overtakes, portalSnapshots: snapshots,
            summary: summary(of: outcomes, overtakes: overtakes, snapshots: snapshots)
        )
    }

    /// `leg` standing at its call `position`, ready at `ready`.
    private static func state(of leg: ScheduledTrainLeg, at position: Int, ready: Int64) -> DispatchTrainState {
        let call = leg.calls[position]
        let next = leg.calls[position + 1]
        return DispatchTrainState(
            trainID: leg.trainID, tier: leg.tier, readySeconds: ready, scheduledDepartureSeconds: call.departureSeconds,
            canWaitHere: call.stops,
            minimumRunSecondsToNext: next.arrivalSeconds - call.departureSeconds - call.recoveryAllowanceSeconds,
            scheduledArrivalAtNextSeconds: next.arrivalSeconds
        )
    }

    /// A train's outcome from its records: the most it was late, where it
    /// was on time again for good, and its turnaround.
    ///
    /// The station it recovered at: after the last station where it was
    /// late at all (arriving or leaving), the next one; or that station
    /// itself when it arrived late there but left on time.
    private static func outcome(of leg: ScheduledTrainLeg, records: [DelayCascadeReport.StationRecord]) -> DelayCascadeReport.TrainOutcome {
        let worst = records.map { max($0.arrivalDelaySeconds, $0.departureDelaySeconds) }.max() ?? 0
        let terminal = records.last?.arrivalDelaySeconds ?? 0
        var recovery: Int?
        if let lastLate = records.lastIndex(where: { $0.arrivalDelaySeconds > 0 || $0.delaySeconds > 0 }) {
            if records[lastLate].delaySeconds == 0 {
                recovery = lastLate
            } else if lastLate + 1 < records.count {
                recovery = lastLate + 1
            }
        }
        let recovered = recovery.map { records[$0] }
        return DelayCascadeReport.TrainOutcome(
            trainID: leg.trainID, tier: leg.tier, stations: records, maximumDelaySeconds: worst, terminalDelaySeconds: terminal,
            recoveryStationID: recovered?.stationID,
            recoveredAtSeconds: recovered.flatMap { $0.departureSeconds ?? $0.arrivalSeconds },
            turnaround: leg.turnaround.map { computeTurnaroundRecovery(arrivalDelaySeconds: terminal, policy: $0) }
        )
    }

    private static func summary(
        of outcomes: [DelayCascadeReport.TrainOutcome], overtakes: [OvertakeDecision], snapshots: [PortalDelaySnapshot]
    ) -> DelayCascadeReport.Summary {
        DelayCascadeReport.Summary(
            maximumDelaySeconds: outcomes.map(\.maximumDelaySeconds).max() ?? 0,
            affectedTrainCount: outcomes.filter(\.wasDelayed).count,
            unrecoveredTrainCount: outcomes.filter { $0.terminalDelaySeconds > 0 }.count,
            totalTerminalDelaySeconds: outcomes.reduce(Int64(0)) { $0 + $1.terminalDelaySeconds },
            totalAbsorbedSeconds: outcomes.reduce(Int64(0)) { $0 + ($1.turnaround?.absorbedSeconds ?? 0) },
            totalPropagatedReturnDelaySeconds: outcomes.reduce(Int64(0)) { $0 + ($1.turnaround?.propagatedReturnDelaySeconds ?? 0) },
            crossRegionSpilloverSeconds: snapshots.reduce(Int64(0)) { $0 + $1.delaySeconds },
            unplannedOvertakeCount: overtakes.filter { !$0.wasPlanned }.count
        )
    }
}
