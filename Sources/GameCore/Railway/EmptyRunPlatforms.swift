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

extension GameWorld {
    /// Decision 1286: the berths of `station` that an empty run of `line`
    /// to it, a train `length` long, keeps to; `nil` where it may stop at
    /// any, as before: `station` is a depot or none of the line's stops,
    /// the line names no list of platforms (decision 740), neither rule
    /// (see this file's head) leaves any berth out, or none is left.
    /// Kept in `memo`: it reads the line, the stations and the network.
    func ownBerths(of line: ServiceLine, at station: StationID, length: Int64, memo: inout PathMemo) -> Set<Berth>? {
        let key = PathMemo.OwnBerths(line: line.id, station: station, length: length)
        if let known = memo.ownBerths[key] { return known }
        let worked = workedOutOwnBerths(of: line, at: station, length: length, memo: &memo)
        memo.ownBerths[key] = .some(worked)
        return worked
    }

    /// ``ownBerths(of:at:length:memo:)`` for `train`'s line; `nil` for a
    /// train of no line.
    func ownBerths(of train: Train, at station: StationID, memo: inout PathMemo) -> Set<Berth>? {
        guard let index = assignedLineIndex(of: train.id, known: &memo.trainLines) else { return nil }
        return ownBerths(of: lines[index], at: station, length: train.length, memo: &memo)
    }

    /// ``ownBerths(of:at:length:memo:)``, worked out. Never inlined: its
    /// callers are the departure's deep ones.
    @inline(never)
    private func workedOutOwnBerths(of line: ServiceLine, at station: StationID, length: Int64, memo: inout PathMemo) -> Set<Berth>? {
        var routes: [LineRoutePreference] = []
        for service in 0..<line.serviceCount { routes += line.routes(ofService: service) }
        guard routes.contains(where: { !$0.alternates.isEmpty }), self.station(id: station)?.isDepot == false else { return nil }
        let stops = line.stops.indices.filter { line.stops[$0] == station }
        guard !stops.isEmpty else { return nil }
        let all = berths(of: station, length: length)
        let into = routes.filter { stops.contains($0.to) }
        let own: [Berth]
        if into.contains(where: { !$0.alternates.isEmpty }) {
            // Rule 1: the platforms its legs into the stop name.
            let named = Set(into.flatMap { [$0.platform] + $0.alternates })
            own = all.filter { berth in named.contains { stands(berth, at: $0) } }
        } else {
            // Rule 2: a way on to a platform of the list of a leg on.
            var ahead: [StationID: Set<Berth>] = [:]
            for (from, to) in legsOn(of: line, from: stops) {
                let lists = routes.filter { $0.from == from && $0.to == to && !$0.alternates.isEmpty }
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

    /// Decision 1286: the legs `line`'s services take on from its stops
    /// `stops` (indices in its stops, of one station), each once, in
    /// ascending order: a run's from one of its calls to the next
    /// (decision 133), a ring's either way round, and otherwise a
    /// service's out and back.
    private func legsOn(of line: ServiceLine, from stops: [Int]) -> [(from: Int, to: Int)] {
        var orders: [[Int]] = []
        if line.hasRuns {
            var seen: Set<[Int]> = []
            for run in line.runs {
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
    func ownDepartures(of candidate: Train, stop: Int, cycle: Int64, memo: inout PathMemo) -> [Train]? {
        guard candidate.isDeadheading, candidate.timetable.indices.contains(stop), let position = candidate.position,
              case .onEdge(let first, _) = position
        else { return nil }
        let station = candidate.timetable[stop].station
        guard let own = ownBerths(of: candidate, at: station, memo: &memo) else { return nil }
        var departures: [Train] = []
        var tried: Set<TrackEdgeID> = []
        let bound = candidate.movement.remainingEdges.last ?? first.edge
        if own.contains(where: { $0.traversal.edge == bound }) {
            departures.append(candidate)
            tried.insert(bound)
        }
        for berth in berths(of: station, length: candidate.length) where own.contains(berth) && tried.insert(berth.traversal.edge).inserted {
            let there = own.filter { $0.traversal.edge == berth.traversal.edge }
            guard let path = ownWay(from: position, toStation: station, for: candidate, eligible: there, memo: &memo), path.distance > 0
            else { continue }
            departures.append(rerouted(candidate, along: path, stop: stop, cycle: cycle))
        }
        return departures.isEmpty ? nil : departures
    }
}
