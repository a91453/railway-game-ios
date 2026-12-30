// Curve speed limits on the running side (ARCHITECTURE decision 217): the
// world's switch, and the limits a run or a planned leg meets on its way
// (``CurveSpeedLimit``, ``LimitedRunningCurve``).

extension GameWorld {
    /// Turns the curve speed limits on or off (decision 217). A train
    /// already on its way keeps its run; the next one that sets off, and
    /// the next timetable a line plans, keep to them.
    public mutating func setCurveSpeedLimits(_ enabled: Bool) {
        guard enabled != curveSpeedLimits else { return }
        curveSpeedLimits = enabled
        passengerPlan = PassengerPlanCache()
        passengerRouteMemo = PassengerRouteMemo()
        routeMemo = RouteMemo()
    }

    /// The curve speed limits a run of `train` meets over its next
    /// `distance` world units, from where its head is, along the rest of
    /// its path (see ``RailwayNetwork/speedLimits(from:offset:through:distance:trailing:)``),
    /// held for its length: empty with ``curveSpeedLimits`` off.
    func speedLimitsAhead(of train: Train, distance: Int64) -> [TrackSpeedLimit] {
        guard curveSpeedLimits, case .onEdge(let first, let offset)? = train.position else { return [] }
        return network.speedLimits(from: first, offset: offset, through: traversalsAhead(of: train), distance: distance, trailing: train.length,
                                   below: train.performance.topSpeed)
    }

    /// The rest of the path of `train` after the edge its head is on, as far
    /// as its track is there.
    private func traversalsAhead(of train: Train) -> [TrackTraversal] {
        guard case .onEdge(let first, _)? = train.position else { return [] }
        var traversals: [TrackTraversal] = []
        var node = network.edge(first.edge)?.end(of: first.direction)
        for id in train.movement.remainingEdges {
            guard let at = node, let traversal = network.edge(id)?.traversal(leaving: at) else { break }
            traversals.append(traversal)
            node = network.edge(id)?.end(of: traversal.direction)
        }
        return traversals
    }

    /// The curve speed limits below `topSpeed` a train `placement` meets
    /// along `path`: empty with ``curveSpeedLimits`` off.
    func speedLimits(from placement: TrainPlacement, along path: TrainPath, below topSpeed: Int64) -> [TrackSpeedLimit] {
        guard curveSpeedLimits, case .onEdge(let first, let offset) = placement.position else { return [] }
        return network.speedLimits(from: first, offset: offset, through: path.traversals, distance: path.distance, trailing: placement.length,
                                   below: topSpeed)
    }

    /// The run `train`, a service's held up on its way, sets off again on
    /// over `route`, what is left of its route (see ``resumeRun(_:at:)``).
    /// Decision 207: with realistic operation, fitted to the time left to
    /// its scheduled arrival; otherwise as fast as it can. Decisions 2205
    /// and 2439: under the curve limits exactly when the leg set off under
    /// them, asked again as then: whether the timetable's own time for the
    /// leg fits the whole of it, not the time left (being late never drops
    /// the limits, decision 306), nor what is left of the way (which nearly
    /// always fits, and put a leg that had set off without the limits under
    /// them after one stop).
    ///
    /// Decision 2439: on its way to a passing place (see
    /// ``isAtPassingPlace(_:)``) it goes as fast as it can, as it does from
    /// there (``goingOn(_:)``): the timetable's time is for its call, beyond.
    func resumedRun(of train: Train, over route: [TrackStretch]) -> ServiceRun? {
        guard case .travellingToStop(let stop, let cycle)? = train.execution, let end = route.last else { return nil }
        let left = route.reduce(Int64(0)) {
            let (sum, overflow) = $0.addingReportingOverflow($1.to - $1.from)
            return overflow ? .max : sum
        }
        if endsElsewhere(end, than: train.timetable[stop].station) { return run(of: train, length: left) }
        let scheduled = realisticOperation ? secondsToScheduledArrival(of: train, stop: stop, cycle: cycle) : nil
        guard let call = train.call(before: stop, cycle: cycle), followsRealTimetable(train) else {
            return run(of: train, length: left, scheduled: scheduled)
        }
        let timetabled = train.scheduledArrival(of: stop, cycle: cycle).seconds - train.scheduledDeparture(of: call.stop, cycle: call.cycle).seconds
        return run(of: train, length: left, scheduled: scheduled, timetabled: timetabled, leg: wholeLeg(of: train, since: call.stop, left: left))
    }

    /// Whether `end`, the last stretch of a route, ends at a platform of
    /// other stations than `station` only.
    private func endsElsewhere(_ end: TrackStretch, than station: StationID) -> Bool {
        guard let length = network.length(ofEdge: end.traversal.edge) else { return false }
        let chainage = end.traversal.direction == .forward ? end.to : length - end.to
        let there = network.platforms(on: end.traversal.edge).filter { $0.start <= chainage && chainage <= $0.end }
        return !there.isEmpty && !there.contains { $0.station == station }
    }

    /// Decision 2439: the whole leg `train` is on, with `left` world units
    /// of its route to go: its length from where the train set off from
    /// timetable entry `stop`, and the curve limits it met from there.
    ///
    /// Nothing saved says where it set off, so it is found again behind the
    /// train: along the edges it has entered (``TrainMovement/cursor``) or
    /// its body lies on, whichever goes farther, and from there the shortest
    /// way back to a berth of the call's station. The entered edges are
    /// gone once the train is on the last of them, or was given another way
    /// (``follow(_:_:)``). `nil` with ``curveSpeedLimits`` off, and when no
    /// such way is left (its track was removed).
    func wholeLeg(of train: Train, since stop: Int, left: Int64) -> (length: Int64, limits: [TrackSpeedLimit])? {
        guard curveSpeedLimits, case .onEdge(let head, let offset)? = train.position else { return nil }
        let call = train.timetable[stop]
        let entered = train.movement.edges[..<train.movement.cursor].dropLast()
        let known = train.trailEdges.count > entered.count ? train.trailEdges : entered.reversed()
        guard let behind = trailTraversals(behind: head, trail: known) else { return nil }
        // From the head's edge back.
        var way = [head] + behind
        func length(of traversal: TrackTraversal) -> Int64 { network.length(ofEdge: traversal.edge)! }
        // Where its head may have set off (``berths(of:length:)``): at the end
        // of a platform, or, turned round there (or by the trip before,
        // which only its being short of the end tells), where its tail
        // had stood.
        let platforms = network.platforms(of: call.station).filter { $0.length >= train.length }
        func setOff(on traversal: TrackTraversal, upTo end: Int64) -> Int64? {
            platforms.filter { $0.edge == traversal.edge }.flatMap { platform in
                let berth = traversal.direction == .forward ? platform.end : length(of: traversal) - platform.start
                let turned = berth - (platform.length - train.length)
                return call.reverses ? [turned] : [berth, turned]
            }.filter { $0 <= end }.max()
        }
        // It set off from before the first edge it entered.
        var from: Int64?
        for index in way.indices.dropFirst(train.movement.cursor) {
            guard let found = setOff(on: way[index], upTo: index == 0 ? offset : length(of: way[index])) else { continue }
            from = found
            way.removeSubrange((index + 1)...)
            break
        }
        if from == nil, let last = way.last,
           let back = path(from: .onEdge(last.reversed, offset: length(of: last)), toStation: call.station, length: train.length,
                           eligible: Set(berths(of: call.station, length: train.length)), keepingLeft: false, avoiding: []),
           let first = back.traversals.last?.reversed {
            way += back.traversals.map(\.reversed)
            from = setOff(on: first, upTo: length(of: first))
        }
        guard let from, let first = way.last else { return nil }
        let gone = way.dropFirst().reduce(offset - from) { $0 + length(of: $1) }
        let (whole, overflow) = gone.addingReportingOverflow(left)
        guard gone >= 0, !overflow else { return nil }
        let limits = network.speedLimits(from: first, offset: from, through: way.dropLast().reversed() + traversalsAhead(of: train),
                                         distance: whole, trailing: train.length, below: train.performance.topSpeed)
        return (whole, limits)
    }

    /// Whether `train` serves a line of real runs (decision 133), whose
    /// timetable the curve limits never make it late for.
    ///
    /// Decision 1038: each line read in place rather than copied whole
    /// into a closure (the copies were a twentieth of a tick of Taiwan
    /// bought whole); the same lines asked the same thing.
    func followsRealTimetable(_ train: Train) -> Bool {
        for index in lines.indices where !lines[index].runs.isEmpty && lines[index].trains.contains(train.id) { return true }
        return false
    }
}
