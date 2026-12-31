// A train turns back inside a depot (decision 1994, P1-E1). At many real
// depots the lead does not reach every siding: it runs in on a track at the
// end of the yard, a headshunt, and the rest of the sidings leave that track
// backwards. A train runs in on the headshunt, turns round and backs onto
// its siding, and goes out the same way: to the headshunt, round, and out.
//
// A way never turns straight back (``GameWorld/path(from:toStation:length:)``),
// so such sidings, inside ones here, were never reached: a depot counted
// them as room, sent a train in for them and left it on the lead. Decision
// 1701 turns an empty run back at a station of the line. This is the same
// inside the depot, for lines with runs and depots, in two empty runs, and
// nothing new is saved: a run inside the yard is an empty run whose
// timetable starts and ends at the depot (``GameWorld/yard(ofRun:)``).
//
// - In: a train from outside runs to a siding it reaches as before, or, with
//   those taken, to a free headshunt (``GameWorld/yardRoom(_:_:for:)``).
//   From there it is sent on to a free inside siding
//   (``GameWorld/trainPuttingAway(of:memo:)``). It stays on the headshunt
//   when none is free, unless it would shut in a train of another line.
// - Out: an inside train is sent to a free headshunt in time to go on from
//   there to the run it is for (``GameWorld/trainComingForward(of:memo:)``).
//   From there it leaves as any train of the depot does.
//
// A train is sent onto a headshunt or an inside siding only when no train
// stands there, is bound for it or was sent for it before, so of two trains
// one never waits for the track the other stands on. Under traffic control
// its route is asked for like any other's, so the track it turns round on
// and the points between are its own while it moves.
//
// A depot whose sidings are all reached from outside has no yard here
// (``GameWorld/depotYard(_:length:paths:)`` is `nil`) and is run as before.

extension GameWorld {
    // MARK: - The yard

    /// Decision 1994: a depot with sidings reached only by turning back
    /// inside it.
    struct DepotYard: Hashable, Sendable {
        /// Each inside siding (no way leads there from outside without
        /// turning back) with the headshunts it is reached from, in ID
        /// order: sidings reached from outside, from which, turned round, a
        /// way leads to it.
        let turns: [TrackEdgeID: [TrackEdgeID]]
        /// The sidings neither reached from outside nor from a headshunt:
        /// no room for anyone.
        let cutOff: Set<TrackEdgeID>
        /// Every headshunt of ``turns``.
        let headshunts: Set<TrackEdgeID>
    }

    /// Decision 1994: the yard of depot `station` for a train `length`
    /// long, or `nil` when every siding the train fits is reached from
    /// outside, or none is reached by turning back. It reads the network
    /// and which stations are depots, and is kept in `paths`.
    func depotYard(_ station: StationID, length: Int64, paths: inout PathMemo) -> DepotYard? {
        let key = PathMemo.DepotYardKey(station: station, length: length)
        if let known = paths.depotYards[key] { return known }
        let yard = workedOutDepotYard(station, length: length, paths: &paths)
        paths.depotYards[key] = .some(yard)
        return yard
    }

    private func workedOutDepotYard(_ station: StationID, length: Int64, paths: inout PathMemo) -> DepotYard? {
        guard self.station(id: station)?.isDepot == true else { return nil }
        let sidings = Set(berths(of: station, length: length).map(\.traversal.edge)).sorted()
        guard let first = sidings.first, sidings.count > 1 else { return nil }
        let others = self.sidings(except: first, cache: &paths.depotSidings).subtracting(sidings)
        var reached: Set<TrackEdgeID> = []
        var around: [TrackEdgeID: Set<TrackEdgeID>] = [:]
        for siding in sidings {
            if let shut = trackShutIn(from: siding, keepingOff: others) { around[siding] = shut } else { reached.insert(siding) }
        }
        guard !around.isEmpty, !reached.isEmpty else { return nil }
        var turns: [TrackEdgeID: [TrackEdgeID]] = [:]
        for (siding, track) in around {
            let headshunts = reached.intersection(track)
            if !headshunts.isEmpty { turns[siding] = headshunts.sorted() }
        }
        guard !turns.isEmpty else { return nil }
        return DepotYard(turns: turns, cutOff: Set(around.keys).subtracting(turns.keys), headshunts: Set(turns.values.joined()))
    }

    /// Decision 1994: the track a train setting off from `edge`, either way
    /// and never turning straight back, can come to, or `nil` when some of
    /// it is a platform of a station that is no depot: a way out. It keeps
    /// off `sidings`, as a way to such a station does (decision 209), and
    /// off closed track.
    private func trackShutIn(from edge: TrackEdgeID, keepingOff sidings: Set<TrackEdgeID>) -> Set<TrackEdgeID>? {
        var seen: Set<TrackTraversal> = [TrackTraversal(edge: edge, direction: .forward), TrackTraversal(edge: edge, direction: .backward)]
        var ahead = Array(seen)
        while let last = ahead.popLast() {
            for next in transitions(after: last) where !sidings.contains(next.edge) && !network.isClosed(next.edge) && seen.insert(next).inserted {
                if network.platforms(on: next.edge).contains(where: { station(id: $0.station)?.isDepot == false }) { return nil }
                ahead.append(next)
            }
        }
        return Set(seen.map(\.edge))
    }

    /// Decision 1994: the depot inside whose yard `train` runs, or ran last:
    /// its timetable is an empty run from a depot to the same depot. `nil`
    /// for any other train.
    func yard(ofRun train: Train) -> StationID? {
        guard train.timetable.count == 2, train.timetable[0].station == train.timetable[1].station,
              station(id: train.timetable[0].station)?.isDepot == true
        else { return nil }
        return train.timetable[0].station
    }

    /// The edge `train`'s head is on, or `nil` when it is not placed.
    private func headEdge(of train: Train) -> TrackEdgeID? {
        guard case .onEdge(let traversal, _)? = train.position else { return nil }
        return traversal.edge
    }

    /// Decision 1994: whether `train` stands on an inside siding of depot
    /// `station` (``DepotYard/turns``), so that it comes forward to a
    /// headshunt before it leaves.
    func standsInside(_ train: Train, depot station: StationID, paths: inout PathMemo) -> Bool {
        guard let yard = depotYard(station, length: train.length, paths: &paths), let edge = headEdge(of: train) else { return false }
        return yard.turns[edge] != nil
    }

    // MARK: - Room

    /// Decision 1994: what a yard has left for a train
    /// (``yardRoom(_:_:for:)``).
    struct YardRoom {
        /// The sidings reached from outside that are no headshunt, with a
        /// berth now.
        var plain: Set<TrackEdgeID> = []
        /// The empty headshunts.
        var headshunts: Set<TrackEdgeID> = []
        /// The headshunts with a berth only behind the trains standing there
        /// (decision 1725).
        var behind: Set<TrackEdgeID> = []
        /// The inside sidings with a berth now.
        var open: Set<TrackEdgeID> = []
        /// How many more trains like it each inside siding takes in the end,
        /// one after another; none for a full one.
        var inside: [TrackEdgeID: Int] = [:]

        /// The inside sidings with some left that are reached from
        /// `headshunt`.
        func inside(from headshunt: TrackEdgeID, _ yard: DepotYard) -> Set<TrackEdgeID> {
            Set(inside.keys.filter { yard.turns[$0]?.contains(headshunt) == true })
        }

        /// Takes a place on the first inside siding, in ID order, that is
        /// reached from `headshunt`, if there is one.
        mutating func takeInside(from headshunt: TrackEdgeID, _ yard: DepotYard) {
            guard let siding = inside(from: headshunt, yard).min(), let left = inside[siding] else { return }
            inside[siding] = left > 1 ? left - 1 : nil
        }
    }

    /// Decision 1994: what of depot `station`'s `yard` is left for `train`,
    /// by where the other trains stand and are bound for, less one for each
    /// train that comes before it:
    ///
    /// - a train standing on a headshunt, or on its way to one, will want a
    ///   place inside, in ID order (`train` itself among them; not one on
    ///   the same headshunt, which it stands in the way of or waits for);
    /// - then each train sent to this depot that has no siding yet, in the
    ///   order they were sent: one coming forward takes a headshunt, one
    ///   from outside a plain siding, or else a headshunt and a place
    ///   inside. `train` takes its turn among them once it is sent.
    func yardRoom(_ station: StationID, _ yard: DepotYard, for train: Train) -> YardRoom {
        let use = depotUse(station, besides: train.id).sidings
        let behind: Set<TrackEdgeID> = hasTandemSidings(station, length: train.length)
            ? Set(tandemBerths(station, for: train).behind.map(\.traversal.edge)) : []
        /// The headshunt `train` stands on to go further in, or runs to.
        func headshunt(of train: Train) -> TrackEdgeID? {
            let ends = train.execution != nil && train.timetable.last?.station == station
            if ends, let last = train.movement.edges.last { return yard.headshunts.contains(last) ? last : nil }
            guard ends || train.execution == nil, let head = headEdge(of: train), yard.headshunts.contains(head) else { return nil }
            return head
        }
        /// The inside siding `train` stands on or runs to.
        func siding(of train: Train) -> TrackEdgeID? {
            let ends = train.execution != nil && train.timetable.last?.station == station
            guard let edge = (ends ? train.movement.edges.last : nil) ?? headEdge(of: train), yard.turns[edge] != nil else { return nil }
            return edge
        }
        var room = YardRoom()
        for platform in network.platforms(of: station) where platform.length >= train.length && !yard.cutOff.contains(platform.edge) {
            let edge = platform.edge, isEmpty = use[edge] == nil
            let hasBerth = isEmpty || behind.contains(edge)
            if yard.headshunts.contains(edge) {
                if isEmpty { room.headshunts.insert(edge) } else if hasBerth { room.behind.insert(edge) }
            } else if yard.turns[edge] != nil {
                if hasBerth { room.open.insert(edge) }
                let there = trains.filter { $0.id != train.id && siding(of: $0) == edge }
                guard there.allSatisfy({ stablesWith(train.id, $0.id) }) else { continue }
                let left = Self.stablingSlots(platform: platform.length, length: train.length) - there.count
                if left > 0 { room.inside[edge] = left }
            } else if hasBerth {
                room.plain.insert(edge)
            }
        }
        /// Where a train's turn comes: those on a headshunt first, then
        /// those sent, by when, then the rest.
        func turn(of train: Train) -> (rank: Int, sent: Int64, id: TrainID)? {
            if headshunt(of: train) != nil { return (0, 0, train.id) }
            guard train.execution != nil, train.timetable.last?.station == station, train.movement.edges.isEmpty,
                  self.yard(ofRun: train) == station || !isStopped(train, at: station) else { return nil }
            return (1, train.times?.arrival.seconds ?? .max, train.id)
        }
        let own = turn(of: train) ?? (2, 0, train.id), standing = headshunt(of: train)
        let before = trains.compactMap { other in
            other.id == train.id ? nil : turn(of: other).map { (turn: $0, train: other) }
        }.filter { $0.turn < own }.sorted { $0.turn < $1.turn }
        for (_, other) in before {
            if let edge = headshunt(of: other) {
                if edge != standing { room.takeInside(from: edge, yard) }
            } else if let head = headEdge(of: other), let headshunts = yard.turns[head] {
                if let taken = headshunts.first(where: room.headshunts.contains) { room.headshunts.remove(taken) }
            } else if let plain = room.plain.min() {
                room.plain.remove(plain)
            } else if let taken = room.headshunts.sorted().first(where: { !room.inside(from: $0, yard).isEmpty }) ?? room.headshunts.min() {
                room.headshunts.remove(taken)
                room.takeInside(from: taken, yard)
            }
        }
        return room
    }

    /// Decision 1994: the sidings of `room` that `train`, from outside, may
    /// run in to: a plain one; with none, a headshunt it can be put away
    /// from, or may stay on (``mayStay(_:on:_:of:)``).
    private func enterableSidings(_ room: YardRoom, _ yard: DepotYard, for train: Train, of station: StationID) -> Set<TrackEdgeID> {
        guard room.plain.isEmpty else { return room.plain }
        let hasRuns = assignedLine(of: train.id).flatMap { line(id: $0) }?.hasRuns == true
        let empty = room.headshunts.filter { hasRuns && !room.inside(from: $0, yard).isEmpty || mayStay(train, on: $0, yard, of: station) }
        guard empty.isEmpty else { return empty }
        // Behind trains that stay there themselves.
        return room.behind.filter { room.inside(from: $0, yard).isEmpty && mayStay(train, on: $0, yard, of: station) }
    }

    /// Decision 1994: whether `train` may stand overnight on `headshunt` of
    /// depot `station`: every train inside that could only come out by it
    /// (every other headshunt it has is taken) is sent out for the same runs
    /// (``stablesWith(_:_:)``), so that this one leaves first.
    private func mayStay(_ train: Train, on headshunt: TrackEdgeID, _ yard: DepotYard, of station: StationID) -> Bool {
        let use = depotUse(station, besides: train.id).sidings
        return trains.allSatisfy { other in
            guard other.id != train.id else { return true }
            let ends = other.execution != nil && other.timetable.last?.station == station
            guard let siding = (ends ? other.movement.edges.last : nil) ?? headEdge(of: other), let headshunts = yard.turns[siding],
                  headshunts.contains(headshunt), !headshunts.contains(where: { $0 != headshunt && use[$0] == nil })
            else { return true }
            return stablesWith(train.id, other.id)
        }
    }

    /// Decision 1994: how many more trains like `train`, from outside, depot
    /// `station` has a siding for in the end: ``depotSidingsLeft(_:for:paths:)``
    /// for one with a `yard`. More than may run in now: they come in one
    /// after another over the headshunts.
    func yardSidingsLeft(_ station: StationID, _ yard: DepotYard, for train: Train) -> Int {
        let room = yardRoom(station, yard, for: train)
        let hasRuns = assignedLine(of: train.id).flatMap { line(id: $0) }?.hasRuns == true
        return room.plain.count + (hasRuns ? room.inside.values.reduce(0, +) : 0) + room.headshunts.count { mayStay(train, on: $0, yard, of: station) }
    }

    /// Decision 1994: the berths ``freeDepotBerths(_:for:paths:)`` gives at
    /// depot `station`, one with a `yard`: for a train on a run inside it,
    /// of the free headshunts or inside sidings its own is reached from (of
    /// all of them when none is free: it waits for one); for any other, of
    /// the sidings it may run in to, `nil` when there are none.
    func yardBerths(_ station: StationID, _ yard: DepotYard, for train: Train) -> Set<Berth>? {
        let room = yardRoom(station, yard, for: train)
        if train.execution != nil, self.yard(ofRun: train) == station, let siding = headEdge(of: train) {
            let (free, all) = yardTargets(from: siding, yard, room: room)
            if !all.isEmpty { return yardBerths(on: free.isEmpty ? all : free, of: station, for: train) }
        }
        let sidings = enterableSidings(room, yard, for: train, of: station)
        // Off the headshunt a train coming forward was sent for, when there
        // is another.
        let wanted = Set(trains.compactMap { other -> TrackEdgeID? in
            guard other.id != train.id, other.execution != nil, other.movement.edges.isEmpty, self.yard(ofRun: other) == station,
                  let head = headEdge(of: other), let headshunts = yard.turns[head], headshunts.count == 1 else { return nil }
            return headshunts[0]
        })
        let kept = sidings.subtracting(wanted)
        let berths = yardBerths(on: kept.isEmpty ? sidings : kept, of: station, for: train)
        return berths.isEmpty ? nil : berths
    }

    /// Decision 1994: where a train on `siding` of a yard turns back to: from
    /// an inside siding its headshunts, from a headshunt the inside sidings
    /// it reaches; those of `room`, and all of them.
    private func yardTargets(from siding: TrackEdgeID, _ yard: DepotYard, room: YardRoom) -> (free: Set<TrackEdgeID>, all: Set<TrackEdgeID>) {
        if let headshunts = yard.turns[siding] {
            return (room.headshunts.intersection(headshunts), Set(headshunts))
        }
        return (room.inside(from: siding, yard).intersection(room.open), Set(yard.turns.keys.filter { yard.turns[$0]!.contains(siding) }))
    }

    /// The berths `train` may run to on `sidings` of depot `station`: of an
    /// empty siding or, decision 1725, behind the trains standing on one.
    private func yardBerths(on sidings: Set<TrackEdgeID>, of station: StationID, for train: Train) -> Set<Berth> {
        if hasTandemSidings(station, length: train.length) {
            let berths = tandemBerths(station, for: train)
            let free = (berths.empty + berths.behind).filter { sidings.contains($0.traversal.edge) }
            if !free.isEmpty { return Set(free) }
        }
        return Set(berths(of: station, length: train.length).filter { sidings.contains($0.traversal.edge) })
    }

    // MARK: - Runs inside the yard

    /// Decision 1994: how long before a run it could leave on a train on a
    /// headshunt stays there rather than be put away: a quarter of an hour,
    /// about what going in and coming forward again take.
    static let yardStay: Int64 = 15 * GameTime.secondsPerMinute

    /// Decision 1994: the empty run of `train` of `line`, standing in depot
    /// `station`, to the nearest of `sidings` there, turned round first or
    /// not, with where it ends: `out` when it comes forward to go on, by
    /// `onward`. `nil` when no way leads there.
    private func yardRun(of line: ServiceLine, for train: Train, in station: StationID, to sidings: Set<TrackEdgeID>, out: Bool, paths: inout PathMemo) -> (trip: LineTrip, end: TrainPlacement)? {
        guard !sidings.isEmpty, let placement = train.placement else { return nil }
        let eligible = yardBerths(on: sidings, of: station, for: train)
        var best: (seconds: Int64, turns: Bool, end: TrainPlacement)?
        for turns in [true, false] {
            let from = turns ? turnedRound(placement) : placement
            guard let path = path(from: from.position, toStation: station, length: train.length, eligible: eligible, keepingLeft: true, memo: &paths), path.distance > 0,
                  let seconds = plannedSeconds(length: path.distance, line: line, limits: speedLimits(from: from, along: path, below: line.performance.topSpeed)),
                  best.map({ seconds < $0.seconds }) ?? true
            else { continue }
            best = (seconds, turns, self.placement(from, after: path))
        }
        guard let best else { return nil }
        let trip = LineTrip(
            turnsFirst: best.turns,
            journey: LineJourney(start: placement.position, legs: [], roundTripSeconds: 0),
            deadhead: LineTrip.DeadheadRun(from: station, to: station, seconds: best.seconds, turnsBack: out)
        )
        return (trip, best.end)
    }

    /// Decision 1994: the way of `train` of `line`, inside depot `station`,
    /// out to `stop` for ``runPullOut(of:to:way:memo:)``: its run to the
    /// nearest headshunt it is reached from, taken or not, and, as
    /// ``LineTrip/DeadheadRun/onward``, the dwell there and the way on.
    func pullOutFromInside(of line: ServiceLine, for train: Train, in station: StationID, to stop: StationID, way: RingDirection?, paths: inout PathMemo) -> LineTrip? {
        guard let yard = depotYard(station, length: train.length, paths: &paths), let siding = headEdge(of: train), let headshunts = yard.turns[siding],
              let (trip, end) = yardRun(of: line, for: train, in: station, to: Set(headshunts), out: true, paths: &paths), let own = trip.deadhead
        else { return nil }
        var there = train
        stand(&there, at: end)
        guard let on = emptyRun(of: line, for: there, to: [stop], facing: way, paths: &paths)?.deadhead else { return nil }
        return LineTrip(turnsFirst: trip.turnsFirst, journey: trip.journey, deadhead: LineTrip.DeadheadRun(
            from: station, to: station, seconds: own.seconds, turnsBack: true, onward: ServiceDwell.terminalMinimum + on.seconds, bound: stop
        ))
    }

    /// Decision 1994: `line`'s trains in the order ``runPullOut(of:to:way:memo:)``
    /// asks those standing in depot `station`: in ID order, but, with trains
    /// inside, those on a headshunt first, so that it is free for them.
    func trainsByWayOut(of line: ServiceLine, from station: StationID, paths: inout PathMemo) -> [TrainID] {
        var first: [TrainID] = []
        var inside = false
        for id in line.trains {
            guard let index = trainIndexFast(of: id), trains[index].execution == nil,
                  let yard = depotYard(station, length: trains[index].length, paths: &paths), let head = headEdge(of: trains[index]) else { continue }
            if yard.turns[head] != nil { inside = true } else if yard.headshunts.contains(head) { first.append(id) }
        }
        return inside && !first.isEmpty ? first + line.trains.filter { !first.contains($0) } : line.trains
    }

    /// Decision 1994: a run that wants a train out of a depot: by when it is
    /// to leave there, the stop the run is from, and the way there.
    private struct YardCall {
        let at: Int64
        let stop: StationID
        let trip: LineTrip
    }

    /// Decision 1994: the moments by which trains must leave depot `station`
    /// from where `train` stands, earliest first, for the runs of `line`
    /// within ``runDepotLookahead`` that find no train at their stop
    /// (``runsMissingTrains(_:ready:)``), nor one of a run still to leave
    /// that ends there before (``arrivalsToCome(of:at:way:)``): a train
    /// comes forward long before its run, when the line's own trains for it
    /// have not left yet; and that this depot, of the line's,
    /// sends one to (``runPullOut(of:to:way:memo:)``), by a run straight out
    /// or one that turns back at a station (decision 1701). `coming` is how
    /// many seconds from now it is there to leave: only the runs it can
    /// still be in time for count (decision 296), and a train that stands
    /// at the stop by then takes any of them (decision 302).
    private func yardCalls(of line: ServiceLine, in station: StationID, for train: Train, after coming: Int64, memo: inout DispatchMemo) -> [YardCall] {
        let now = clock.now.seconds
        var calls: [YardCall] = []
        var seen: Set<StationID> = []
        for stop in line.stops where seen.insert(stop).inserted {
            for way in runWays(of: line) {
                let soon = pendingRunStarts(of: line, from: stop, way: way, paths: &memo.directions.paths)
                    .filter { $0 - LineRun.earliestDispatch - Self.runDepotLookahead <= now }
                guard !soon.isEmpty else { continue }
                guard runPullOut(of: line, to: stop, way: way, memo: &memo).map({ $0.trip.deadhead?.from == station }) ?? true,
                      let trip = emptyRun(of: line, for: train, to: [stop], facing: way, paths: &memo.directions.paths)
                        ?? (way == nil ? turnBackRun(of: line, for: train, to: [stop], paths: &memo.directions.paths) : nil),
                      let run = trip.deadhead
                else { continue }
                let lead = Self.lead(of: run) * GameTime.secondsPerMinute, there = now + coming + lead
                let ready = runTrainsReady(of: line, at: stop, way: way, paths: &memo.directions.paths).map { $0 <= there ? Int64.min : $0 }
                calls += Self.runsMissingTrains(soon, ready: (ready + arrivalsToCome(of: line, at: stop, way: way)).sorted())
                    .filter { $0 + LineRun.latestDispatch >= there }
                    .map { YardCall(at: $0 - LineRun.earliestDispatch - lead, stop: stop, trip: trip) }
            }
        }
        return calls.sorted { $0.at < $1.at }
    }

    /// Decision 1994: those of `calls` from a stop with a berth for `train`
    /// now (``endHasRoom(_:for:memo:)``, decision 290); all of them without
    /// traffic control.
    private func withRoom(_ calls: [YardCall], for train: Train, paths: inout PathMemo) -> [YardCall] {
        guard isTrafficControlEnabled else { return calls }
        return calls.filter { endHasRoom($0.stop, for: train, memo: &paths) }
    }

    /// Decision 1994: when the runs of `line` that end at `station` and have
    /// still to send a train out (``pendingRunStarts(of:from:way:)``) are to
    /// arrive there, with `way` those going that way round a ring.
    private func arrivalsToCome(of line: ServiceLine, at station: StationID, way: RingDirection?) -> [Int64] {
        let now = clock.now.seconds
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        var arrivals: [Int64] = []
        for (index, run) in line.runs.enumerated() where line.stops[run.to] == station && (way == nil || run.way == way) && line.sends(run) {
            guard let last = run.times.last else { continue }
            for day in (today - 1)...(today + 1) where day >= 0 && run.runs(onDay: day) && (line.runDays[index] ?? -1) < day && run.fits(onDay: day) {
                let start = run.start(onDay: day)
                if start + LineRun.latestDispatch >= now { arrivals.append(start + last.arrival - run.times[0].departure) }
            }
        }
        return arrivals
    }

    /// Decision 1994: how many trains of `line`, other than `id`, stand
    /// without a service in depot `station` where they can leave from, come
    /// forward there, or came out of a depot to turn back at a station
    /// (decision 1701): those that take its runs first.
    private func trainsForward(of line: ServiceLine, in station: StationID, besides id: TrainID?, paths: inout PathMemo) -> Int {
        var count = 0
        for other in line.trains where other != id {
            guard let index = trainIndexFast(of: other), trains[index].movement.rate > 0 else { continue }
            let train = trains[index]
            if train.execution != nil {
                if yard(ofRun: train) == station && turnsBack(train) || isTurningBack(train, of: line, outOfDepot: true) { count += 1 }
            } else if isStopped(train, at: station) ? !standsInside(train, depot: station, paths: &paths) : isTurningBack(train, of: line, outOfDepot: true) {
                count += 1
            }
        }
        return count
    }

    /// Decision 1994: a train inside `depot` to come forward, by its index:
    /// when, its run to the headshunt, itself standing there, and its way on.
    struct YardMove {
        let depot: StationID
        let at: Int64
        let index: Int
        let trip: LineTrip
        let forward: Train
        let onward: LineTrip
    }

    /// Decision 1994: for each depot of `line` with trains of it inside
    /// (``standsInside(_:depot:paths:)``), the first of them in ID order
    /// that has a free headshunt to come forward to, with its run there and
    /// when it is to set off: in time to leave from there for the first of
    /// the line's runs that the trains before it
    /// (``trainsForward(of:in:besides:paths:)``) do not take, from a stop
    /// with a berth for it, as a train that leaves a depot is sent
    /// (decision 290): on the headshunt it would be in the way of the
    /// trains that stand there, should they want to come in.
    func trainsToComeForward(of line: ServiceLine, memo: inout DispatchMemo) -> [YardMove] {
        var found: [YardMove] = []
        for depot in line.depots {
            for id in line.trains {
                guard let index = trainIndexFast(of: id) else { continue }
                let train = trains[index]
                guard train.execution == nil, train.movement.rate > 0, isStopped(train, at: depot),
                      let yard = depotYard(depot, length: train.length, paths: &memo.directions.paths), let siding = headEdge(of: train), yard.turns[siding] != nil,
                      let run = yardRun(of: line, for: train, in: depot, to: yardTargets(from: siding, yard, room: yardRoom(depot, yard, for: train)).free,
                                        out: true, paths: &memo.directions.paths),
                      !isBoxedIn(train, at: depot, turned: run.trip.turnsFirst)
                else { continue }
                var there = train
                stand(&there, at: run.end)
                let coming = run.trip.deadhead.map { Self.lead(of: $0) * GameTime.secondsPerMinute } ?? 0
                let calls = withRoom(yardCalls(of: line, in: depot, for: there, after: coming, memo: &memo), for: train, paths: &memo.directions.paths)
                let before = trainsForward(of: line, in: depot, besides: id, paths: &memo.directions.paths)
                if before < calls.count { found.append(YardMove(depot: depot, at: calls[before].at - coming, index: index, trip: run.trip, forward: there, onward: calls[before].trip)) }
                break
            }
        }
        return found
    }

    /// Decision 1994: the train of `line` to send forward from an inside
    /// siding of a depot now, with its run to a headshunt, or `nil`: the
    /// first of ``trainsToComeForward(of:memo:)`` whose time has come and,
    /// under traffic control, whose route is free. Not one whose way on is
    /// held while a train wants in: by one that would run in here now, which
    /// goes first, or the two would wait for each other, one on the
    /// headshunt; nor while one has no siding to run in to, for which it
    /// would be put away again at once (``trainPuttingAway(of:memo:)``).
    func trainComingForward(of line: ServiceLine, memo: inout DispatchMemo) -> (index: Int, trip: LineTrip)? {
        guard hasYard(line, paths: &memo.directions.paths) else { return nil }
        for move in trainsToComeForward(of: line, memo: &memo) where move.at <= clock.now.seconds {
            guard canSetOff(trains[move.index], on: move.trip, of: line, memo: &memo) else { continue }
            if let holder = holder(of: move.forward, on: move.onward, of: line, memo: &memo),
               isWanted(move.depot, memo: &memo) || runsIn(holder, to: move.depot, memo: &memo) { continue }
            return (move.index, move.trip)
        }
        return nil
    }

    /// Decision 1994: whether, under traffic control, train `id` would run
    /// in to `depot` now: its line sends it there
    /// (``runDepotEntryCandidates(of:memo:)``), with a siding for it and its
    /// route free.
    private func runsIn(_ id: TrainID, to depot: StationID, memo: inout DispatchMemo) -> Bool {
        guard let line = lines.first(where: { $0.hasRuns && $0.trains.contains(id) }), line.depots.contains(depot),
              let index = runDepotEntryCandidates(of: line, memo: &memo).first(where: { trains[$0].id == id }),
              let entry = runDepotEntry(of: line, index: index, memo: &memo), entry.trip.deadhead?.to == depot else { return false }
        return canSetOff(trains[index], on: entry.trip, of: line, memo: &memo)
    }

    /// Decision 1994: the train of `line` to put away now, from a headshunt
    /// of a depot to an inside siding, with its run there, or `nil`: the
    /// first in ID order with an inside siding left for it, but one that a
    /// run of the line leaving within ``yardStay`` still wants, and, under
    /// traffic control, whose route is free.
    func trainPuttingAway(of line: ServiceLine, memo: inout DispatchMemo) -> (index: Int, trip: LineTrip)? {
        guard hasYard(line, paths: &memo.directions.paths) else { return nil }
        for depot in line.depots {
            for id in line.trains {
                guard let index = trainIndexFast(of: id) else { continue }
                let train = trains[index]
                guard train.execution == nil, train.movement.rate > 0, isStopped(train, at: depot),
                      let yard = depotYard(depot, length: train.length, paths: &memo.directions.paths), let siding = headEdge(of: train), yard.headshunts.contains(siding)
                else { continue }
                if let trip = puttingAway(index, of: line, in: depot, yard, from: siding, memo: &memo) { return (index, trip) }
            }
        }
        return nil
    }

    /// ``trainPuttingAway(of:memo:)`` for `trains[index]`, on headshunt
    /// `siding` of `depot` without a service.
    private func puttingAway(_ index: Int, of line: ServiceLine, in depot: StationID, _ yard: DepotYard, from siding: TrackEdgeID, memo: inout DispatchMemo) -> LineTrip? {
        let train = trains[index]
        guard let run = yardRun(of: line, for: train, in: depot, to: yardTargets(from: siding, yard, room: yardRoom(depot, yard, for: train)).free,
                                out: false, paths: &memo.directions.paths),
              !isBoxedIn(train, at: depot, turned: run.trip.turnsFirst)
        else { return nil }
        let before = trainsForward(of: line, in: depot, besides: train.id, paths: &memo.directions.paths)
        var soon = yardCalls(of: line, in: depot, for: train, after: 0, memo: &memo).filter { $0.at <= clock.now.seconds + Self.yardStay }
        // While a train outside wants in, only for a run from a stop with a
        // berth, the way there free: the one that wants in may be the one
        // that stands there, or on the way.
        if soon.count > before, isWanted(depot, memo: &memo) {
            soon = withRoom(soon, for: train, paths: &memo.directions.paths).filter { canSetOff(train, on: $0.trip, of: line, memo: &memo) }
        }
        guard soon.count <= before, canSetOff(train, on: run.trip, of: line, memo: &memo) else { return nil }
        return run.trip
    }

    /// Decision 1994: whether, under traffic control, `depot` is wanted by a
    /// train outside: one its line would send there now
    /// (``runDepotEntryCandidates(of:memo:)``) that has no siding to run in
    /// to, or one of a deadlock, which the dispatcher may
    /// send there to end it (``runTrainEmptyToDepot(in:memo:)``).
    private func isWanted(_ depot: StationID, memo: inout DispatchMemo) -> Bool {
        let served = lines.filter { $0.hasRuns && $0.depots.contains(depot) }
        for line in served {
            for index in runDepotEntryCandidates(of: line, memo: &memo) where !depotHasRoom(depot, for: trains[index], paths: &memo.directions.paths) {
                if emptyRun(of: line, for: trains[index], to: line.depots, paths: &memo.directions.paths)?.deadhead?.to == depot { return true }
            }
        }
        let stuck = deadlockedTrains(memo: &memo)
        return !stuck.isEmpty && served.contains { $0.trains.contains(where: stuck.contains) }
    }

    /// Decision 2171: the trains of ``deadlockedTrains()``, with the world
    /// they were worked out for. Every line with a yard asks for them as the
    /// dispatcher goes through the lines, and again as the next minute it
    /// wakes at is looked for, nearly always of the same world.
    struct DeadlockedTrains {
        let trains: [Train]
        let lines: [ServiceLine]
        let now: GameTime
        let ids: Set<TrainID>
    }

    /// ``deadlockedTrains()``, searched for once for as long as the trains,
    /// the lines and the second stay as they were: within one call of
    /// ``advance(ticks:)`` nothing else it reads changes without one of
    /// them. The search keeps holders of its own, as it always has: whom a
    /// claim binds reads the clock too (decisions 836, 850), so the step's
    /// may be of another second. It is lent the step's paths and the like
    /// (``DirectionMemo/exchangeRoutes(with:)``, decision 1306).
    private func deadlockedTrains(memo: inout DispatchMemo) -> Set<TrainID> {
        if let known = memo.deadlocked, known.now == clock.now, known.trains == trains, known.lines == lines {
            if let audit = Self.answerAudit {
                audit.deadlocksKept += 1
                precondition(known.ids == Set(deadlockedTrains()), "the deadlocked trains kept are not those searched for again")
            }
            return known.ids
        }
        let ids: Set<TrainID>
        if isTrafficControlEnabled {
            var asked = DirectionMemo()
            asked.exchangeRoutes(with: &memo.directions)
            ids = Set(deadlock(memo: &asked).keys)
            asked.exchangeRoutes(with: &memo.directions)
        } else {
            ids = Set(deadlockedTrains())
        }
        if let audit = Self.answerAudit {
            audit.deadlocksSearched += 1
            precondition(ids == Set(deadlockedTrains()), "the deadlocked trains found with the step's paths are not those found without")
        }
        memo.deadlocked = DeadlockedTrains(trains: trains, lines: lines, now: clock.now, ids: ids)
        return ids
    }

    /// Whether a train of `line` stands on a headshunt of one of its depots,
    /// without a service, with an inside siding left for it: it is put away
    /// as soon as no run wants it (``trainPuttingAway(of:memo:)``).
    func hasTrainOnAHeadshunt(of line: ServiceLine, paths: inout PathMemo) -> Bool {
        for depot in line.depots {
            for id in line.trains {
                guard let index = trainIndexFast(of: id), trains[index].execution == nil, trains[index].movement.rate > 0,
                      let yard = depotYard(depot, length: trains[index].length, paths: &paths), let siding = headEdge(of: trains[index]), yard.headshunts.contains(siding),
                      !yardRoom(depot, yard, for: trains[index]).inside(from: siding, yard).isEmpty
                else { continue }
                return true
            }
        }
        return false
    }

    /// Whether some depot of `line` has a yard for its trains.
    private func hasYard(_ line: ServiceLine, paths: inout PathMemo) -> Bool {
        guard line.hasRuns, clock.now.seconds >= 0 else { return false }
        for depot in line.depots {
            for id in line.trains {
                guard let index = trainIndexFast(of: id) else { continue }
                if depotYard(depot, length: trains[index].length, paths: &paths) != nil { return true }
            }
        }
        return false
    }

    /// Whether `train` could take its route now, sent on `trip`: always
    /// without traffic control.
    private func canSetOff(_ train: Train, on trip: LineTrip, of line: ServiceLine, memo: inout DispatchMemo) -> Bool {
        holder(of: train, on: trip, of: line, memo: &memo) == nil
    }

    /// The train that holds the route of `train` sent on `trip` now, or
    /// `nil` when it could take it, as always without traffic control.
    private func holder(of train: Train, on trip: LineTrip, of line: ServiceLine, memo: inout DispatchMemo) -> TrainID? {
        guard isTrafficControlEnabled, let leaving = firstDeparture(of: train, on: trip, calling: line.stops),
              case .held(let holder) = reservingDeparture(leaving, memo: &memo.directions) else { return nil }
        return holder
    }

    /// Decision 1994: those of `starts` that find no train of `ready`, as
    /// ``runsWithoutTrains(_:ready:)`` counts them.
    static func runsMissingTrains(_ starts: [Int64], ready: [Int64]) -> [Int64] {
        var next = 0
        return starts.sorted().filter { start in
            guard next < ready.count, ready[next] <= start else { return true }
            next += 1
            return false
        }
    }
}
