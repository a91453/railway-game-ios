// An empty run turns back at a station on its way (decision 1701,
// EMPTY-RUN-TURNS-AT-STATION; decision 621's next step). An empty run is
// one way that never turns straight back (``GameWorld/emptyRun(of:for:to:facing:paths:)``),
// from where the train stands or turned round there. A depot laid as the
// real one is, with a lead that joins the main line at one end only, is
// then reached from that end alone: a train from the other end has to run
// past the points to a station, turn round at a platform and run back in,
// and a train out of the depot for a run from the other end the same the
// other way. The game laid a triangle at each depot instead, so that both
// ends reached it.
//
// A line with runs and depots now sends such a train in two empty runs,
// each as before, and nothing new is saved:
//
// 1. Where no way leads to where the train is wanted, an empty run to a
//    stop of the line it can turn round at for there
//    (``GameWorld/turnBackRun(of:for:to:paths:)``): a platform from which,
//    turned round, the way on is open. Its timetable turns the train round
//    at that stop (``LineTrip/DeadheadRun/turnsBack``), which is how the
//    run is known while it lasts and after: it keeps to those platforms
//    (``GameWorld/turnBackBerths(of:leaving:to:from:memo:)``).
// 2. From there the train is one waiting at a stop as any other. Into a
//    depot it goes as any train one too many does (decision 221). Out of
//    one, it is sent on to the stop its run leaves from as a train out of
//    the depot would be (``GameWorld/turnBackPullOut(of:to:soon:ready:memo:)``),
//    and is not sent back in while a run still wants it.
//
// A line whose trains reach their depots without turning back is run as
// before: every rule here starts where the empty run as it was finds no
// way at all.

extension GameWorld {
    // MARK: - The run

    /// Decision 1701: the berths of `station` at which a train `length`
    /// long, turned round where it stands, has a way to one of `targets`.
    func turnBackBerths(at station: StationID, for targets: [StationID], length: Int64, paths: inout PathMemo) -> Set<Berth> {
        var found: Set<Berth> = []
        for berth in berths(of: station, length: length) {
            let turned = turnedRound(TrainPlacement(position: .onEdge(berth.traversal, offset: berth.offset), trailEdges: [], length: length))
            if targets.contains(where: { path(from: turned.position, toStation: $0, length: length, memo: &paths) != nil }) { found.insert(berth) }
        }
        return found
    }

    /// Decision 1701: the empty run that takes `train`, stopped at a
    /// station with no way to any of `targets` (as it stands or turned
    /// round), to the stop of `line` it turns back at soonest for one of
    /// them: a stop that is no depot, to a berth there from which, turned
    /// round, a way leads to the target. Of those, the one whose two runs
    /// and the least dwell between them take least (then the first stop
    /// in the line's order, the first target, as it stands). `nil` when
    /// none does, or for a train not stopped at a station.
    ///
    /// The run it gives ends at that stop and turns the train round there
    /// (``LineTrip/DeadheadRun/turnsBack``); ``LineTrip/DeadheadRun/bound``
    /// is the target and ``LineTrip/DeadheadRun/onward`` the dwell and the
    /// way on.
    func turnBackRun(of line: ServiceLine, for train: Train, to targets: [StationID], paths: inout PathMemo) -> LineTrip? {
        guard let placement = train.placement, let here = stationsStoppedAt(by: train.id).first, !targets.isEmpty else { return nil }
        var best: (total: Int64, seconds: Int64, turns: Bool, at: StationID, bound: StationID)?
        var seen: Set<StationID> = []
        for stop in line.stops where seen.insert(stop).inserted {
            guard stop != here, !targets.contains(stop), station(id: stop)?.isDepot == false else { continue }
            for target in targets {
                let eligible = turnBackBerths(at: stop, for: [target], length: train.length, paths: &paths)
                guard !eligible.isEmpty else { continue }
                for turns in [false, true] {
                    let from = turns ? turnedRound(placement) : placement
                    guard let first = path(from: from.position, toStation: stop, length: train.length, eligible: eligible, keepingLeft: true, memo: &paths),
                          first.distance > 0,
                          let seconds = plannedSeconds(length: first.distance, line: line, limits: speedLimits(from: from, along: first, below: line.performance.topSpeed))
                    else { continue }
                    let there = turnedRound(self.placement(from, after: first))
                    guard let second = path(from: there.position, toStation: target, length: train.length, memo: &paths) else { continue }
                    var onward = ServiceDwell.terminalMinimum
                    if second.distance > 0 {
                        guard let least = plannedSeconds(length: second.distance, line: line, limits: speedLimits(from: there, along: second, below: line.performance.topSpeed)) else { continue }
                        onward += least
                    }
                    if best == nil || seconds + onward < best!.total { best = (seconds + onward, seconds, turns, stop, target) }
                }
            }
        }
        guard let best else { return nil }
        return LineTrip(
            turnsFirst: best.turns,
            journey: LineJourney(start: placement.position, legs: [], roundTripSeconds: 0),
            deadhead: LineTrip.DeadheadRun(from: here, to: best.at, seconds: best.seconds, turnsBack: true, onward: best.total - best.seconds, bound: best.bound)
        )
    }

    /// Decision 1701: whether `train`'s timetable is an empty run that
    /// turns back where it ends (see ``turnBackRun(of:for:to:paths:)``):
    /// two stops, the last one turning it round. Asked of a train on that
    /// run, and of one standing where it ended (a train keeps its
    /// timetable once a run is over).
    func turnsBack(_ train: Train) -> Bool {
        train.timetable.count == 2 && train.timetable[1].reverses
    }

    /// Decision 1701: whether `train` of `line` is on its way to turn back
    /// (``turnsBack(_:)``), or stands without a service where it did,
    /// having come from a depot (`outOfDepot`) or from a stop.
    func isTurningBack(_ train: Train, of line: ServiceLine, outOfDepot: Bool) -> Bool {
        guard turnsBack(train), (station(id: train.timetable[0].station)?.isDepot == true) == outOfDepot,
              // Decision 1994: not one turning back inside its depot.
              yard(ofRun: train) == nil else { return false }
        if train.execution != nil { return train.isDeadheading }
        return isStopped(train, at: train.timetable[1].station) && !isInDepot(train, of: line)
    }

    /// Decision 1701: the berths `train`, on an empty run that turns back
    /// at `call` (``turnsBack(_:)``) and leaving stop `stop` from `start`,
    /// runs to there: those from which, turned round, a way leads on to
    /// where it is bound. Into a depot, to one of its line's depots; out
    /// of one, to a stop next to `call` on its line that it has no way to
    /// from `start` (the run it is for leaves beyond there). `nil` for
    /// any other departure, or where no berth is one.
    func turnBackBerths(of train: Train, leaving stop: Int, to call: StationID, from start: TrainPosition, memo: inout PathMemo) -> Set<Berth>? {
        guard train.isDeadheading, stop == 0, turnsBack(train), station(id: call)?.isDepot == false,
              let index = assignedLineIndex(of: train.id, known: &memo.trainLines)
        else { return nil }
        let line = lines[index]
        guard line.hasRuns, !line.depots.isEmpty else { return nil }
        var targets: [StationID] = []
        if station(id: train.timetable[0].station)?.isDepot == true {
            for at in line.stops.indices where line.stops[at] == call {
                for next in [at - 1, at + 1] where line.stops.indices.contains(next) && !targets.contains(line.stops[next]) && line.stops[next] != call {
                    if path(from: start, toStation: line.stops[next], length: train.length, memo: &memo) == nil { targets.append(line.stops[next]) }
                }
            }
        } else {
            targets = line.depots
        }
        let berths = turnBackBerths(at: call, for: targets, length: train.length, paths: &memo)
        return berths.isEmpty ? nil : berths
    }

    // MARK: - Into a depot

    /// Decision 1701: how many trains of `line` other than `train` are on
    /// their way to turn back, or stand where they did, `outOfDepot` or
    /// bound for one (``isTurningBack(_:of:outOfDepot:)``).
    func trainsTurningBack(of line: ServiceLine, besides train: Train, outOfDepot: Bool) -> Int {
        line.trains.count { id in
            guard id != train.id, let index = trainIndexFast(of: id) else { return false }
            return isTurningBack(trains[index], of: line, outOfDepot: outOfDepot)
        }
    }

    /// Decision 1701: the empty run that sends `trains[index]` of `line`,
    /// with no way into any of its depots, to turn back for one
    /// (``turnBackRun(of:for:to:paths:)``), and the train as it would
    /// leave on it. Only for a depot with a siding for it (decision 280)
    /// beyond those the trains already turning back for a depot will
    /// take, and under traffic control only with a free berth to turn
    /// back at beyond those such trains on their way there will take:
    /// one sent with none would wait on the main line for a platform.
    func turnBackDepotEntry(of line: ServiceLine, index: Int, memo: inout DispatchMemo) -> (trip: LineTrip, leaving: Train?)? {
        let train = trains[index]
        let before = trainsTurningBack(of: line, besides: train, outOfDepot: false)
        var depots: [StationID] = []
        for depot in line.depots where depotSidingsLeft(depot, for: train, paths: &memo.directions.paths) > before { depots.append(depot) }
        guard let trip = turnBackRun(of: line, for: train, to: depots, paths: &memo.directions.paths), let run = trip.deadhead, let bound = run.bound else { return nil }
        if isTrafficControlEnabled {
            let eligible = turnBackBerths(at: run.to, for: [bound], length: train.length, paths: &memo.directions.paths)
            let free = Set(freeEndBerths(run.to, for: train, memo: &memo.directions.paths).filter(eligible.contains).map(\.traversal.edge))
            let coming = line.trains.count { id in
                guard id != train.id, let other = self.train(id: id), other.execution != nil, other.isDeadheading, turnsBack(other) else { return false }
                return other.timetable[1].station == run.to
            }
            guard free.count > coming else { return nil }
        }
        return (trip, firstDeparture(of: train, on: trip, calling: line.stops))
    }

    /// Decision 280's count, for decision 1701: how many more of depot
    /// `station`'s sidings that `train` fits have no train's head on them
    /// than trains bound there (other than `train`) have yet to reach one
    /// (``depotHasRoom(_:for:)`` is whether it is above 0).
    ///
    /// Decision 1725: at a depot with a siding for two such trains
    /// (``hasTandemSidings(_:length:)``), how many more of its sidings have
    /// a berth `train` may run to now, on an empty siding or behind the
    /// trains standing on one (``tandemBerths(_:for:)``), than trains
    /// bound there have no siding yet (``depotUse(_:besides:)``): a siding
    /// takes one train on its way at a time, so that the one bound for
    /// its far slot is there first.
    ///
    /// Decision 1994: at a depot where some sidings are reached only by
    /// turning back inside it, those too, one train after another
    /// (``yardSidingsLeft(_:_:for:)``).
    func depotSidingsLeft(_ station: StationID, for train: Train, paths: inout PathMemo) -> Int {
        if let yard = depotYard(station, length: train.length, paths: &paths) { return yardSidingsLeft(station, yard, for: train) }
        if hasTandemSidings(station, length: train.length) {
            return tandemBerths(station, for: train).left
        }
        let sidings = Set(berths(of: station, length: train.length).map(\.traversal.edge))
        var taken: Set<TrackEdgeID> = []
        var coming = 0
        for other in trains where other.id != train.id {
            var head: TrackEdgeID?
            if case .onEdge(let traversal, _)? = other.position { head = traversal.edge }
            if let head, sidings.contains(head) {
                taken.insert(head)
            } else if other.execution != nil, other.timetable.last?.station == station {
                coming += 1
            }
        }
        return sidings.subtracting(taken).count - coming
    }

    // MARK: - Out of a depot

    /// Decision 1701: the train of `line` to send towards `station`, which
    /// no train standing in its depots has a way to
    /// (``runPullOut(of:to:way:memo:)`` found none), for the runs leaving
    /// there at `soon` that the trains `ready` there leave without one:
    ///
    /// - a train that came out of a depot and turned back
    ///   (``isTurningBack(_:of:outOfDepot:)``), standing without a
    ///   service, with its empty run on to `station`: the first in ID
    ///   order that has one;
    /// - else, while the runs without a train are more than the trains
    ///   already turning back out of a depot, the first train in ID order
    ///   of the depot whose first has the shortest way round, with its
    ///   run to turn back (``turnBackRun(of:for:to:paths:)``).
    func turnBackPullOut(of line: ServiceLine, to station: StationID, soon: [Int64], ready: [Int64], memo: inout DispatchMemo) -> (index: Int, trip: LineTrip)? {
        var turning = 0
        for id in line.trains {
            guard let index = trainIndexFast(of: id), isTurningBack(trains[index], of: line, outOfDepot: true) else { continue }
            turning += 1
            guard trains[index].execution == nil, trains[index].movement.rate > 0, !isStopped(trains[index], at: station),
                  let trip = emptyRun(of: line, for: trains[index], to: [station], paths: &memo.directions.paths)
            else { continue }
            return (index, trip)
        }
        guard Self.runsWithoutTrains(soon, ready: (ready + Array(repeating: clock.now.seconds, count: turning)).sorted()) > 0 else { return nil }
        var best: (index: Int, trip: LineTrip, seconds: Int64)?
        for depot in line.depots {
            // Decision 1725: the first that is not boxed in on its siding.
            var first: (index: Int, trip: LineTrip)?
            for id in line.trains {
                guard let index = trainIndexFast(of: id), trains[index].execution == nil, trains[index].movement.rate > 0, isStopped(trains[index], at: depot),
                      // Decision 1994: one inside comes forward first.
                      !standsInside(trains[index], depot: depot, paths: &memo.directions.paths) else { continue }
                guard let trip = turnBackRun(of: line, for: trains[index], to: [station], paths: &memo.directions.paths) else { break }
                if isBoxedIn(trains[index], at: depot, turned: trip.turnsFirst) { continue }
                first = (index, trip)
                break
            }
            guard let (index, trip) = first, let run = trip.deadhead, best.map({ run.seconds + run.onward < $0.seconds }) ?? true else { continue }
            best = (index, trip, run.seconds + run.onward)
        }
        return best.map { ($0.index, $0.trip) }
    }

    /// Decision 1701: the leads, in seconds (see ``lead(of:)``), of the
    /// empty runs ``turnBackPullOut(of:to:soon:ready:memo:)`` may send
    /// towards `station`, whatever the runs there: of each train standing
    /// where it turned back out of a depot, its run on, and of the first
    /// train in each depot, its run to turn back. When a run falls due by
    /// one of them is when the dispatcher next has something to do
    /// (``minutesUntilRunDepotMove(of:memo:)``).
    func turnBackLeads(of line: ServiceLine, to station: StationID, memo: inout DispatchMemo) -> [Int64] {
        var leads: [Int64] = []
        var depots = Set(line.depots)
        for id in line.trains {
            guard let index = trainIndexFast(of: id), trains[index].execution == nil, trains[index].movement.rate > 0 else { continue }
            let train = trains[index]
            var run: LineTrip.DeadheadRun?
            if isTurningBack(train, of: line, outOfDepot: true), !isStopped(train, at: station) {
                run = emptyRun(of: line, for: train, to: [station], paths: &memo.directions.paths)?.deadhead
            } else if let depot = depots.first(where: { isStopped(train, at: $0) }), !standsInside(train, depot: depot, paths: &memo.directions.paths) {
                let trip = turnBackRun(of: line, for: train, to: [station], paths: &memo.directions.paths)
                // Decision 1725: as ``turnBackPullOut(of:to:soon:ready:memo:)``
                // passes over one boxed in on its siding.
                if let trip, isBoxedIn(train, at: depot, turned: trip.turnsFirst) { continue }
                depots.remove(depot)
                run = trip?.deadhead
            }
            if let run { leads.append(Self.lead(of: run) * GameTime.secondsPerMinute) }
        }
        return leads
    }

    /// Decision 1701: whether `trains[index]` of `line`, standing where it
    /// turned back out of a depot, is still wanted beyond: a stop of the
    /// line it has an empty run on to has a run, due within
    /// ``runDepotLookahead``, that the trains ready there leave without
    /// one. It is then not one too many where it stands (it goes on when
    /// its way is free, ``turnBackPullOut(of:to:soon:ready:memo:)``).
    func turnedBackForARun(of line: ServiceLine, index: Int, memo: inout DispatchMemo) -> Bool {
        let train = trains[index]
        guard train.execution == nil, isTurningBack(train, of: line, outOfDepot: true) else { return false }
        let now = clock.now.seconds
        var seen: Set<StationID> = []
        for station in line.stops where seen.insert(station).inserted && !isStopped(train, at: station) {
            let soon = pendingRunStarts(of: line, from: station, paths: &memo.directions.paths).filter { $0 - LineRun.earliestDispatch - Self.runDepotLookahead <= now }
            guard !soon.isEmpty, Self.runsWithoutTrains(soon, ready: runTrainsReady(of: line, at: station, paths: &memo.directions.paths)) > 0,
                  emptyRun(of: line, for: train, to: [station], paths: &memo.directions.paths) != nil
            else { continue }
            return true
        }
        return false
    }
}
