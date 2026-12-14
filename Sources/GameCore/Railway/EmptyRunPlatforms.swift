// An empty run keeps to its own line's platforms (decision 1286,
// CORE-EMPTY-RUN-OWN-PLATFORMS). A leg's list of platforms (decision 740)
// keeps a line's services to the platforms it names; an empty run to one
// of the line's stops (out of a depot for a run, or to another end) is no
// leg of the line, so it stopped at whichever platform of the station it
// reached first or found free. At a station two lines share, each with
// its own platforms, that did no harm while their tracks did not meet.
// Once they do (Hong Kong's Airport Express on the Tung Chung Line's
// track, decision 1281), a Tung Chung Line train out of Siu Ho Wan for a
// run from Hong Kong went up the Airport Express's track to that line's
// platform there, and could not take its run from it: 82 of the line's
// runs a day were late.
//
// Two rules, both read from the lists the line already names, so a line
// without lists is run as before:
//
// 1. At a stop a list of the line leads into, its empty runs stop only at
//    the platforms its legs into that stop name.
// 2. At a stop no list leads into, where every leg the line takes on from
//    it has a list, only at a berth from which one of those lists'
//    platforms can be reached, as the train stands there or turned round
//    (a terminus names one platform, which a list cannot say; decision
//    735's look one call on, for an empty run).
//
// Decision 1398 (LANE-BLIND-EMPTY-RUN-BERTHS): on a line with lanes
// (decision 1304) both lanes' lists were read as one, so a train out of a
// depot for a fast run kept to the stopping trains' platforms as much as
// to the fast trains'. An empty run to a stop is for a run that leaves
// there (``emptyRunLane(of:on:to:memo:)``), and where that run has a lane
// the two rules read only the preferences a run of that lane takes. A
// line without lanes, a run of no lane and an empty run that is for no
// run are run as before.

extension GameWorld {
    /// Decision 1286: the berths of `station` that an empty run of `line`
    /// to it, a train `length` long, keeps to; `nil` where it may stop at
    /// any, as before: `station` is a depot or none of the line's stops,
    /// the line names no list of platforms (decision 740), neither rule
    /// (see this file's head) leaves any berth out, or none is left.
    /// Kept in `memo`: it reads the line, the stations and the network.
    ///
    /// Decision 1398: with `lane`, for an empty run that is for a run of
    /// that lane (``emptyRunLane(of:on:to:memo:)``): the berths the two
    /// rules leave reading only the preferences a run of the lane takes
    /// (its lane's, and a leg's of no lane where the leg names none for
    /// its lane, decision 1304), and at a stop no list leads into only
    /// the legs the lane's runs take on. Where that leaves no berth out,
    /// or none in, the berths of the line whatever the lane, as with no
    /// `lane`: a lane narrows the line's platforms and never adds to
    /// them.
    func ownBerths(of line: ServiceLine, at station: StationID, length: Int64, lane: RunLane? = nil, memo: inout PathMemo) -> Set<Berth>? {
        let key = PathMemo.OwnBerths(line: line.id, station: station, length: length, lane: lane)
        if let known = memo.ownBerths[key] { return known }
        var worked = workedOutOwnBerths(of: line, at: station, length: length, lane: lane, memo: &memo)
        if lane != nil {
            let whole = ownBerths(of: line, at: station, length: length, memo: &memo)
            if let narrowed = worked, let whole {
                // Never a berth the line's lists of every lane leave out.
                let kept = narrowed.intersection(whole)
                worked = kept.isEmpty ? whole : kept
            } else if worked == nil {
                worked = whole
            }
        }
        memo.ownBerths[key] = .some(worked)
        return worked
    }

    /// ``ownBerths(of:at:length:lane:memo:)`` for `train`'s line, and
    /// (decision 1398) the lane of the run its empty run to `station` is
    /// for; `nil` for a train of no line.
    func ownBerths(of train: Train, at station: StationID, memo: inout PathMemo) -> Set<Berth>? {
        guard let index = assignedLineIndex(of: train.id, known: &memo.trainLines) else { return nil }
        let line = lines[index]
        let lane = emptyRunLane(of: train, on: line, to: station, memo: &memo)
        return ownBerths(of: line, at: station, length: train.length, lane: lane, memo: &memo)
    }

    /// ``ownBerths(of:at:length:lane:memo:)``, worked out. Never inlined:
    /// its callers are the departure's deep ones.
    @inline(never)
    private func workedOutOwnBerths(of line: ServiceLine, at station: StationID, length: Int64, lane: RunLane?, memo: inout PathMemo) -> Set<Berth>? {
        var routes: [LineRoutePreference] = []
        for service in 0..<line.serviceCount { routes += line.routes(ofService: service) }
        guard routes.contains(where: { !$0.alternates.isEmpty }), self.station(id: station)?.isDepot == false else { return nil }
        let stops = line.stops.indices.filter { line.stops[$0] == station }
        guard !stops.isEmpty else { return nil }
        let all = berths(of: station, length: length)
        let into = routes.filter { stops.contains($0.to) }
        // Decision 1398: for a run of a lane, the preferences it takes;
        // with no lane every preference, as before.
        let taken = lane.map { Self.preferences(routes, of: line, takenBy: $0) } ?? routes
        let own: [Berth]
        if into.contains(where: { !$0.alternates.isEmpty }) {
            // Rule 1: the platforms its legs into the stop name.
            let leading: [LineRoutePreference] = lane == nil ? into : taken.filter { stops.contains($0.to) }
            let named = Set(leading.flatMap { [$0.platform] + $0.alternates })
            own = all.filter { berth in named.contains { stands(berth, at: $0) } }
        } else {
            // Rule 2: a way on to a platform of the list of a leg on.
            var ahead: [StationID: Set<Berth>] = [:]
            for (from, to) in legsOn(of: line, from: stops, lane: lane) {
                let lists = taken.filter { $0.from == from && $0.to == to && !$0.alternates.isEmpty }
                // A leg on without a list goes on from any berth.
                guard !lists.isEmpty else { return nil }
                let named = Set(lists.flatMap { [$0.platform] + $0.alternates })
                let next = line.stops[to]
                ahead[next, default: []].formUnion(berths(of: next, length: length).filter { berth in named.contains { stands(berth, at: $0) } })
            }
            guard !ahead.isEmpty else { return nil }
            let targets = ahead.sorted { $0.key < $1.key }
            own = all.filter { berth in
                let standing = TrainPlacement(position: .onEdge(berth.traversal, offset: berth.offset), trailEdges: [], length: length)
                return [standing, turnedRound(standing)].contains { placement in
                    targets.contains { path(from: placement.position, toStation: $0.key, length: length, eligible: $0.value, memo: &memo) != nil }
                }
            }
        }
        guard !own.isEmpty, own.count < all.count else { return nil }
        return Set(own)
    }

    /// Decision 1286: whether a train at `berth` stands at `platform`: on
    /// its edge, its head at the platform's far end the way it faces (see
    /// ``berths(of:length:)``).
    private func stands(_ berth: Berth, at platform: TrackPlatform) -> Bool {
        guard berth.traversal.edge == platform.edge, let edge = network.edge(platform.edge) else { return false }
        return berth.offset == (berth.traversal.direction == .forward ? platform.end : edge.length - platform.start)
    }

    // MARK: - The lane of an empty run (decision 1398)

    /// Decision 1398: of `routes`, preferences of `line`, those its runs
    /// of `lane` take (decision 1304): on each leg one of those runs
    /// drives, from a call to its next, the leg's preference of that
    /// lane, or else the leg's of no lane; never the other lane's, nor a
    /// leg's that only the other lane's runs drive (a fast run's leg past
    /// a station, decision 1066, is no leg of a stopping run).
    static func preferences(_ routes: [LineRoutePreference], of line: ServiceLine, takenBy lane: RunLane) -> [LineRoutePreference] {
        var driven: Set<[Int]> = []
        var seen: Set<[Int]> = []
        for run in line.runs where run.lane == lane {
            let calls = line.calls(of: run)
            guard seen.insert(calls).inserted else { continue }
            for (from, to) in zip(calls, calls.dropFirst()) { driven.insert([from, to]) }
        }
        let named = Set(routes.filter { $0.lane == lane }.map { [$0.from, $0.to] })
        return routes.filter { route in
            let leg = [route.from, route.to]
            return driven.contains(leg) && (route.lane == lane || (route.lane == nil && !named.contains(leg)))
        }
    }

    /// Decision 1398: whether `line` has lanes an empty run could be for:
    /// runs, one of them of a lane, and a preference of a lane (decision
    /// 1304). No line had before, and none of the rest is asked of a line
    /// without. Kept in `memo`: it reads the line alone.
    func hasLanes(_ line: ServiceLine, memo: inout PathMemo) -> Bool {
        if let known = memo.lanedLines[line.id] { return known }
        let laned = line.hasRuns && line.routePreferences.contains(where: { $0.lane != nil }) && line.runs.contains(where: { $0.lane != nil })
        memo.lanedLines[line.id] = laned
        return laned
    }

    /// Decision 1398: the lane (decision 1304) of the run that `train`, of
    /// `line`, runs empty to `station` for, sent already or about to be;
    /// `nil` on a line without lanes (``hasLanes(_:memo:)``), at a station
    /// that is none of its stops, when that run has no lane, and when no
    /// run is left for it.
    ///
    /// A train keeps its calls, not what it is for (decision 1304, §6),
    /// and an empty run's calls are where it left and where it goes. So
    /// its run is read from the stop, as the dispatcher finds the run a
    /// train is sent out of a depot for (``runTrainLeavingDepot(of:memo:)``,
    /// ``runsWithoutTrains(_:ready:)``): of the runs still to leave
    /// `station`, earliest first, the first that none of the line's other
    /// trains ahead of it takes. Ahead of it are the trains waiting
    /// there, from now on; the services on their way to end there, from
    /// their arrival (late as they run, under traffic control); and the
    /// other empty runs bound there that are due in before it (then by
    /// ID), whenever they come in: each was sent for a run itself. A
    /// train not sent yet comes after every empty run on its way.
    ///
    /// The lane the train last ran is not asked: where it stands at
    /// `station` matters to the run it takes next, and a train into a
    /// depot keeps to no platform (``ownBerths(of:at:length:lane:memo:)``).
    func emptyRunLane(of train: Train, on line: ServiceLine, to station: StationID, memo: inout PathMemo) -> RunLane? {
        guard hasLanes(line, memo: &memo), let stop = line.stops.firstIndex(of: station) else { return nil }
        let now = clock.now.seconds
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        let index = memo.runIndex(of: line)
        var pending: [(start: Int64, run: Int)] = []
        for place in line.runs(leaving: stop, index: index) where line.sends(line.runs[place]) {
            let run = line.runs[place]
            for day in (today - 2)...(today + 1) where day >= 0 && run.runs(onDay: day) && (line.runDays[place] ?? -1) < day
                && LineRun.fits(lastSecond: index.lastSeconds[place], onDay: day) {
                let start = run.start(onDay: day)
                if start + LineRun.latestDispatch >= now { pending.append((start, place)) }
            }
        }
        guard !pending.isEmpty else { return nil }
        pending.sort { ($0.start, $0.run) < ($1.start, $1.run) }
        // When this train is due there: on its way, its last call; not
        // sent yet, after every empty run that is.
        let onItsWay = train.execution != nil && train.timetable.last?.station == station
        let due = onItsWay ? train.timetable.last?.arrival.seconds ?? .max : Int64.max
        var ahead: [Int64] = []
        for id in line.trains where id != train.id {
            guard let place = trainIndexFast(of: id) else { continue }
            let other = trains[place]
            guard other.execution != nil else {
                if other.placement != nil, other.movement.rate > 0, isStopped(other, at: station) { ahead.append(now) }
                continue
            }
            guard let last = other.timetable.last, last.station == station else { continue }
            if other.isDeadheading {
                if (last.arrival.seconds, id) < (due, train.id) { ahead.append(.min) }
            } else {
                var arrival = last.arrival.seconds
                if isTrafficControlEnabled, let late = lateness(of: id), late > 0 {
                    arrival = arrival.addingReportingOverflow(late).overflow ? .max : arrival + late
                }
                ahead.append(arrival)
            }
        }
        ahead.sort()
        var next = 0
        for (start, run) in pending {
            if next < ahead.count, ahead[next] <= start {
                next += 1
            } else {
                return line.runs[run].lane
            }
        }
        return nil
    }

    /// Decisions 1286 and 1398: whether `other`, on its way to end at
    /// `station`, takes none of the room there of a train kept to `own`
    /// (``ownBerths(of:at:memo:)``), because it is kept to berths that
    /// are none of them: an empty run, to its own line's (and lane's);
    /// under traffic control a service, to the platforms its leg there
    /// lists (decision 740). False with no `own`, and for a train that
    /// may stop at any platform. What ``endHasRoom(_:for:memo:)`` and
    /// ``endsWithRoom(of:besides:for:memo:)`` both leave out of the
    /// trains they count as coming.
    func keepsClear(_ other: Train, of own: Set<Berth>?, at station: StationID, memo: inout PathMemo) -> Bool {
        guard let own else { return false }
        if other.isDeadheading {
            guard let theirs = ownBerths(of: other, at: station, memo: &memo) else { return false }
            return own.isDisjoint(with: theirs)
        }
        guard isTrafficControlEnabled, let last = other.timetable.indices.last, other.timetable[last].station == station,
              let named = platformList(of: other, stop: last, memo: &memo)
        else { return false }
        return !own.contains { berth in named.list.contains { stands(berth, at: $0) } }
    }

    /// Decision 1286: the legs `line`'s services take on from its stops
    /// `stops` (indices in its stops, of one station), each once, in
    /// ascending order: a run's from one of its calls to the next
    /// (decision 133), a ring's either way round, and otherwise a
    /// service's out and back.
    ///
    /// Decision 1398: with `lane`, the legs of the runs of that lane only.
    private func legsOn(of line: ServiceLine, from stops: [Int], lane: RunLane? = nil) -> [(from: Int, to: Int)] {
        var orders: [[Int]] = []
        if line.hasRuns {
            var seen: Set<[Int]> = []
            for run in line.runs where lane == nil || run.lane == lane {
                let calls = line.calls(of: run)
                if seen.insert(calls).inserted { orders.append(calls) }
            }
        } else if line.isRing {
            orders = RingDirection.allCases.map { line.ringCalls($0) }
        } else {
            orders = (0..<line.serviceCount).map { line.routeOrder(service: $0) }
        }
        var legs: Set<[Int]> = []
        for order in orders {
            for (from, to) in zip(order, order.dropFirst()) where from != to && stops.contains(from) { legs.insert([from, to]) }
        }
        return legs.sorted { $0.lexicographicallyPrecedes($1) }.map { ($0[0], $0[1]) }
    }

    /// Decision 1286: the berth `path`, starting along `first`, ends at;
    /// `nil` when its last edge is not on the network.
    func berth(endingAt path: TrainPath, from first: TrackTraversal) -> Berth? {
        let last = path.traversals.last ?? first
        guard let edge = network.edge(last.edge) else { return nil }
        return Berth(traversal: last, offset: path.end ?? edge.length)
    }

    /// Decision 1286: `path`, the way from `start` to station `id` for
    /// `train`, run empty there by its line, or the shortest way to one of
    /// `own` (``ownBerths(of:at:memo:)``) when it ends at none of them and
    /// one is reached; `path` itself with no `own`.
    func keptToOwnBerths(_ path: TrainPath, from start: TrainPosition, toStation id: StationID, for train: Train, own: Set<Berth>?, memo: inout PathMemo) -> TrainPath {
        guard let own, path.distance > 0, let kept = ownWay(from: start, toStation: id, for: train, eligible: own, memo: &memo) else { return path }
        return kept
    }

    /// Decision 1286: the way from `start` to one of `eligible`, own
    /// berths of `train`'s line at station `id`
    /// (``ownBerths(of:at:memo:)``): the shortest that keeps off the track
    /// its line takes only the other way (decision 527's
    /// ``oneWayAgainst(_:length:)``), and where none does the shortest,
    /// keeping left either way. Kept in `memo`.
    ///
    /// The line's own platforms are reached along the line's own track,
    /// and the shortest way there may be the other way's track: out of a
    /// depot beside the line to its end 30 km off, 8 m shorter than the
    /// way its services take. Where another line's trains run that track
    /// too, never calling on it, nothing kept them from setting off
    /// toward such a train as it followed the one ahead (decision 562
    /// holds only a train that stops on a follower's way), and neither
    /// moved again.
    func ownWay(from start: TrainPosition, toStation id: StationID, for train: Train, eligible: Set<Berth>, memo: inout PathMemo) -> TrainPath? {
        guard case .onEdge(let traversal, let offset) = start else { return nil }
        if let index = assignedLineIndex(of: train.id, known: &memo.trainLines) {
            let line = lines[index]
            let query = PathMemo.Query(start: traversal, offset: offset, station: id, length: train.length, eligible: eligible, keepingLeft: true, withLine: line.id)
            let found: TrainPath?
            if let known = memo.found[query] { found = known } else {
                let key = PathMemo.LineAgainst(line: line.id, length: train.length)
                let against: Set<TrackTraversal>
                if let known = memo.against[key] { against = known } else {
                    against = oneWayAgainst(line, length: train.length)
                    memo.against[key] = against
                }
                found = against.isEmpty ? nil : trafficPath(from: start, toStation: id, length: train.length, berthPenalty: [:], edgePenalty: [:], eligible: eligible, forbidden: against)
                memo.found[query] = .some(found)
            }
            if let found { return found }
        }
        return path(from: start, toStation: id, length: train.length, eligible: eligible, keepingLeft: true, memo: &memo)
    }

    /// Decision 1286: whether `path` from `start` ends at one of `own`;
    /// true with no `own`.
    func endsAtOwnBerth(_ path: TrainPath, from start: TrainPosition, own: Set<Berth>?) -> Bool {
        guard let own, case .onEdge(let first, _) = start, let ends = berth(endingAt: path, from: first) else { return true }
        return own.contains(ends)
    }

    /// Decision 1286: `candidate`, an empty run setting off for stop `stop`
    /// (of cycle `cycle`), a stop of its line where it keeps to its own
    /// berths (``ownBerths(of:at:memo:)``), along the way to each of
    /// their platforms: the one its way ends at first, when it is one of
    /// them, then the others in the station's order. Under traffic control
    /// it takes the first of them it can and waits when all are taken, as
    /// a service with a list of platforms does (decision 740, see
    /// ``listedDepartures(of:memo:)``). `nil` for any other train, and
    /// where none of them is reached.
    ///
    /// Decision 1398 (OWN-DEPARTURE-EDGE-ONLY): by platform, not by edge.
    /// Its own way counted as one to its own berths when the edge it
    /// ended on held one of them, wherever on that edge it ended, and
    /// each edge was tried once. Two platforms can lie along one edge (a
    /// long track with a platform at each end, or another line's or
    /// lane's beside its own): bound for the one that is not its own it
    /// went there, and of two of its own on one edge only the nearer was
    /// ever tried. Now its own way counts only when it ends at one of
    /// its own berths (``berthBound(for:)``), and each of its own
    /// platforms is tried once. With one platform to an edge, its own
    /// either way along it, this is what it did before, in the same
    /// order.
    func ownDepartures(of candidate: Train, stop: Int, cycle: Int64, memo: inout PathMemo) -> [Train]? {
        guard candidate.isDeadheading, candidate.timetable.indices.contains(stop), let position = candidate.position else { return nil }
        let station = candidate.timetable[stop].station
        guard let own = ownBerths(of: candidate, at: station, memo: &memo) else { return nil }
        var departures: [Train] = []
        let bound = berthBound(for: candidate).flatMap { own.contains($0) ? $0 : nil }
        if bound != nil { departures.append(candidate) }
        for platform in network.platforms(of: station) {
            let there = own.filter { stands($0, at: platform) }
            guard !there.isEmpty, bound.map({ !there.contains($0) }) ?? true,
                  let path = ownWay(from: position, toStation: station, for: candidate, eligible: there, memo: &memo), path.distance > 0
            else { continue }
            departures.append(rerouted(candidate, along: path, stop: stop, cycle: cycle))
        }
        return departures.isEmpty ? nil : departures
    }

    /// Decision 1398: the berth the way `train` is on ends at: its last
    /// edge the way it runs it, as far along as its path goes. `nil` for
    /// a train that is not placed, or whose path cannot be followed to
    /// its last edge.
    func berthBound(for train: Train) -> Berth? {
        guard case .onEdge(let traversal, _)? = train.position else { return nil }
        let ahead = pathAhead(of: train)
        guard ahead.count == train.movement.remainingEdges.count else { return nil }
        let last = ahead.last ?? traversal
        guard let edge = network.edge(last.edge) else { return nil }
        return Berth(traversal: last, offset: train.movement.end ?? edge.length)
    }
}
