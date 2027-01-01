// Stage V4a, decision 60. overtakeTrackFree / motion.sidingsFor at
// the private reference repository 25229af. Station names and dispatch path IDs
// become directional berths and span/fouling resources on the player's map.
extension GameWorld {
    struct TrafficTrack {
        var berth: Berth
        var body: Set<TrackResource>
        var route: Set<TrackResource>
    }
    struct TrafficMoveKey: Hashable {
        var service: Int
        var point: Int
    }

    /// Where `service` sets off from point `k` standing at `berth`: turned
    /// round at a call marked to reverse, as ``trafficPoints(of:cycle:)``
    /// plans the run that follows it.
    func trafficDeparture(_ service: TrafficService, at k: Int, berth: Berth) -> TrainPosition {
        let point = service.points[k]
        let place = TrainPlacement(position: .onEdge(berth.traversal, offset: berth.offset), trailEdges: [], length: service.train.length)
        return point.calls && service.train.timetable[point.stop].reverses ? turnedRound(place).position : place.position
    }

    /// Local arrival/departure routes through a specific physical berth.
    /// A platform contains the whole body; no reversal or invented track
    /// is allowed. The existing 400 m allowance also bounds this detour.
    func trafficTrack(_ service: TrafficService, at j: Int, berth: Berth) -> TrafficTrack? {
        let points = service.points, point = points[j], length = service.train.length
        let position = TrainPosition.onEdge(berth.traversal, offset: berth.offset)
        let body = j == 0 && service.train.position == position
            ? bodyStretches(of: service.train)
            : [TrackStretch(traversal: berth.traversal, from: berth.offset - length, to: berth.offset)]
        var stretches = body
        var distance: Int64 = 0, normal: Int64 = 0
        if j > 0 {
            let start = trafficDeparture(service, at: j - 1, berth: points[j - 1].berth)
            guard let path = preferredTrafficPath(service, to: point, from: start, berth: berth) ?? trafficPath(from: start, toStation: point.station, length: length,
                                         berthPenalty: [:], edgePenalty: [:], only: berth) else { return nil }
            stretches += trafficStretches(from: start, along: path)
            distance += path.distance; normal += point.distance
        }
        if j + 1 < points.count {
            let next = points[j + 1], leaving = trafficDeparture(service, at: j, berth: berth)
            guard let path = preferredTrafficPath(service, to: next, from: leaving, berth: next.berth) ?? trafficPath(from: leaving, toStation: next.station, length: length,
                                         berthPenalty: [:], edgePenalty: [:], only: next.berth) else { return nil }
            stretches += trafficStretches(from: leaving, along: path)
            distance += path.distance; normal += next.distance
        }
        guard distance <= normal + Self.detourAllowance else { return nil }
        return TrafficTrack(berth: berth,
                            body: Set(resources(covering: body)).union(foulingNodes(covering: body)),
                            route: Set(resources(covering: stretches)).union(foulingNodes(covering: stretches)))
    }

    /// The dispatch-table equivalent: routes actually used by nominal
    /// services with the same previous/next stations and stop/pass kind.
    /// Keep every possibility, rather than picking a convenient one.
    ///
    /// Decision 1235 (TICK-PERF-2): with the plan's points by station
    /// (`index`), only the points at this station are gone through, in
    /// the order the scan of every point of every service goes in, and
    /// the answer is kept by what is read of the point (see
    /// ``TrafficMoveSignature``); without one, the scan below.
    func trafficMoves(_ plan: inout TrafficPlan, service s: Int, at j: Int, index: TrafficPointIndex?) -> [TrafficTrack] {
        guard let index else { return trafficMoves(&plan, service: s, at: j) }
        if let kept = Self.keptTracks(plan.movesAt, s, j) { return kept }
        let moves = movesOfSignature(&plan, service: s, at: j, index: index)
        // Kept as the scan keeps them too, so that both read one answer.
        plan.moves[TrafficMoveKey(service: s, point: j)] = moves
        Self.keepTracks(moves, in: &plan.movesAt, s, j, of: plan.services)
        return moves
    }

    /// What is kept in `table` for point `j` of service `s` (decision 1235).
    static func keptTracks(_ table: [[[TrafficTrack]?]], _ s: Int, _ j: Int) -> [TrafficTrack]? {
        guard s < table.count, j < table[s].count else { return nil }
        return table[s][j]
    }

    /// Keeps `tracks` in `table` for point `j` of service `s` (decision
    /// 1235). A table of another number of services is begun again: it
    /// was filled for a plan with other services.
    static func keepTracks(_ tracks: [TrafficTrack], in table: inout [[[TrafficTrack]?]], _ s: Int, _ j: Int, of services: [TrafficService]) {
        if table.count != services.count { table = services.map { Array(repeating: nil, count: $0.points.count) } }
        guard j < table[s].count else { return }
        table[s][j] = tracks
    }

    /// ``trafficMoves(_:service:at:index:)`` by what is read of the point
    /// (see ``TrafficMoveSignature``), worked out from the points at its
    /// station the first time a point of that signature asks.
    private func movesOfSignature(_ plan: inout TrafficPlan, service s: Int, at j: Int, index: TrafficPointIndex) -> [TrafficTrack] {
        let point = plan.services[s].points[j]
        let before = j > 0 ? plan.services[s].points[j - 1].station : nil
        let after = j + 1 < plan.services[s].points.count ? plan.services[s].points[j + 1].station : nil
        let signature = TrafficMoveSignature(station: point.station, calls: point.calls, before: before, after: after)
        if let kept = plan.movesBySignature[signature] {
            if let audit = Self.answerAudit {
                audit.checked += 1
                audit.answersFromAStationsPoints += 1
                var copy = plan
                copy.moves[TrafficMoveKey(service: s, point: j)] = nil
                precondition(Self.sameTracks(trafficMoves(&copy, service: s, at: j), kept),
                             "the moves kept for a point's stations are not the moves the scan of every point finds")
            }
            return kept
        }
        var moves: [TrafficTrack] = []
        for found in index.points(at: point.station) {
            let n = found.service, k = found.point
            let p = plan.services[n].points[k]
            guard p.calls == point.calls,
                  (k > 0 ? plan.services[n].points[k - 1].station : nil) == before,
                  (k + 1 < plan.services[n].points.count ? plan.services[n].points[k + 1].station : nil) == after else { continue }
            var berth = p.berth
            // A train already standing at its first call uses that
            // physical track, as the bound dispatch route does.
            if k == 0, plan.services[n].train.execution?.stop == 0 {
                let train = plan.services[n].train
                if isStopped(train, at: p.station), case .onEdge(let run, let offset)? = train.position {
                    berth = Berth(traversal: run, offset: offset)
                }
            }
            if let move = keptTrafficTrack(&plan, service: n, at: k, berth: berth),
               !moves.contains(where: { $0.route == move.route }) { moves.append(move) }
        }
        if let audit = Self.answerAudit {
            audit.checked += 1
            audit.answersFromAStationsPoints += 1
            var copy = plan
            copy.moves[TrafficMoveKey(service: s, point: j)] = nil
            precondition(Self.sameTracks(trafficMoves(&copy, service: s, at: j), moves),
                         "the moves found from the points at a station are not the moves the scan of every point finds")
        }
        plan.movesBySignature[signature] = moves
        return moves
    }

    /// Decision 1235 (TICK-PERF-2): what ``trafficMoves(_:service:at:)``
    /// reads of the point it is asked about: its station, whether it
    /// calls there, and the stations of the points before and after it.
    /// Everything else it reads is every service's points and trains, the
    /// same whichever point asks, so two points with the same signature
    /// have the same moves: with Taiwan bought whole some 9,000 points
    /// have a few hundred signatures, and each was scanned for apart.
    struct TrafficMoveSignature: Hashable {
        var station: StationID
        var calls: Bool
        var before: StationID?
        var after: StationID?
    }

    /// Whether two lists of tracks are the same, in order (an audit's
    /// comparison, decision 1235).
    static func sameTracks(_ a: [TrafficTrack], _ b: [TrafficTrack]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.berth == $1.berth && $0.body == $1.body && $0.route == $1.route }
    }

    func trafficMoves(_ plan: inout TrafficPlan, service s: Int, at j: Int) -> [TrafficTrack] {
        let key = TrafficMoveKey(service: s, point: j)
        if let kept = plan.moves[key] { return kept }
        let points = plan.services[s].points, point = points[j]
        let before = j > 0 ? points[j - 1].station : nil
        let after = j + 1 < points.count ? points[j + 1].station : nil
        var moves: [TrafficTrack] = []
        for (n, source) in plan.services.enumerated() {
            for k in source.points.indices {
                let p = source.points[k]
                guard p.station == point.station, p.calls == point.calls,
                      (k > 0 ? source.points[k - 1].station : nil) == before,
                      (k + 1 < source.points.count ? source.points[k + 1].station : nil) == after else { continue }
                var berth = p.berth
                // A train already standing at its first call uses that
                // physical track, as the bound dispatch route does.
                if k == 0, source.train.execution?.stop == 0, isStopped(source.train, at: p.station),
                   case .onEdge(let run, let offset)? = source.train.position {
                    berth = Berth(traversal: run, offset: offset)
                }
                if let move = keptTrafficTrack(&plan, service: n, at: k, berth: berth),
                   !moves.contains(where: { $0.route == move.route }) { moves.append(move) }
            }
        }
        plan.moves[key] = moves
        return moves
    }

    func trafficOvertakeTracks(_ plan: inout TrafficPlan, service s: Int, at j: Int, index: TrafficPointIndex? = nil) -> [TrafficTrack] {
        // Decision 1235: with the points known by station, what `sidings`
        // keeps is kept by service then point too, and read from there.
        if index != nil, let kept = Self.keptTracks(plan.sidingsAt, s, j) { return kept }
        let key = TrafficMoveKey(service: s, point: j)
        if let kept = plan.sidings[key] {
            if index != nil { Self.keepTracks(kept, in: &plan.sidingsAt, s, j, of: plan.services) }
            return kept
        }
        let service = plan.services[s], point = service.points[j]
        guard trafficHasSiding(at: point, train: service.train, known: &plan.hasSiding) else { return [] }
        // Decision 637: the traversals services other than this one run the
        // other way, less its own; counted once a plan, not collected for
        // every service.
        let own = trafficNominalDirections(&plan, service: s)
        let against = trafficOppositeCounts(&plan)
        func opposes(_ t: TrackTraversal) -> Bool {
            (against[t] ?? 0) - (own.contains(t.reversed) ? 1 : 0) > 0 && !own.contains(t)
        }
        // Decision 526: where keeping left takes the train off the straight
        // way, the track it keeps to is the loop and the straight way is the
        // main a passing train keeps to (see ``trafficStraightBerth(_:at:)``).
        let assignedSiding = trafficAssignedSiding(plan, service: s, at: j, index: index)
            || keptStraightBerth(&plan, service: s, at: j).traversal.edge != point.berth.traversal.edge
        let tracks = berths(of: point.station, length: service.train.length).compactMap { berth -> TrafficTrack? in
            guard berth.traversal.edge != point.berth.traversal.edge || assignedSiding,
                  let track = keptTrafficTrack(&plan, service: s, at: j, berth: berth),
                  // Resource sets carry no direction, so check both local
                  // paths too before admitting a newly borrowed main line.
                  !keptTrackDirections(&plan, service: s, at: j, berth: berth).contains(where: opposes) else { return nil }
            return track
        }
        plan.sidings[key] = tracks
        if index != nil { Self.keepTracks(tracks, in: &plan.sidingsAt, s, j, of: plan.services) }
        return tracks
    }

    /// Decision 526: the berth at point `j` of `service` that its way from
    /// the point before takes without keeping left (decision 202): the
    /// straight way through the station, the main line. It is the point's
    /// own berth with keeping left off, at the first point, or when no
    /// such way is found.
    func trafficStraightBerth(_ service: TrafficService, at j: Int) -> Berth {
        let points = service.points, point = points[j]
        guard keepLeft, j > 0 else { return point.berth }
        if !point.calls, !isPassingLoop(edge: point.berth.traversal.edge) { return point.berth }
        let start = trafficDeparture(service, at: j - 1, berth: points[j - 1].berth)
        let eligible: Set<Berth>?
        if j < points.count - 1, stationAvoidsPassingLoops(point.station),
           !point.calls || isPassingLoop(edge: point.berth.traversal.edge) {
            let nonLoops = Set(berths(of: point.station, length: service.train.length).filter { !isPassingLoop(edge: $0.traversal.edge) })
            eligible = nonLoops.isEmpty ? nil : nonLoops
        } else {
            eligible = nil
        }
        guard case .onEdge(let first, _) = start,
              let path = trafficPath(from: start, toStation: point.station, length: service.train.length,
                                     berthPenalty: [:], edgePenalty: [:],
                                     eligible: eligible, keepingLeft: false) else { return point.berth }
        let last = path.traversals.last ?? first
        guard let length = network.edge(last.edge)?.length else { return point.berth }
        return Berth(traversal: last, offset: path.end ?? length)
    }

    /// An explicit stopping track may already be the passing place. The
    /// other train's same directed station corridor supplies the main;
    /// availability still checks every peer movement and the whole body.
    func trafficAssignedSiding(_ plan: TrafficPlan, service s: Int, at j: Int, index: TrafficPointIndex? = nil) -> Bool {
        let service = plan.services[s], p = service.points[j]
        guard p.stop > 0, j > 0, j + 1 < service.points.count,
              let route = routePreference(for: service.train, from: p.stop - 1, to: p.stop),
              (route.platform.station == p.station && route.platform.edge == p.berth.traversal.edge) || route.tracks.contains(p.berth.traversal) else { return false }
        let before = service.points[j - 1].station, after = service.points[j + 1].station
        // Decision 1235: only the points at this station, when they are
        // known by station; whether there is such a point is the same in
        // any order.
        if let index {
            let found = index.points(at: p.station).contains { found in
                let k = found.point, other = plan.services[found.service]
                guard other.train.id != service.train.id, k > 0, k + 1 < other.points.count else { return false }
                return other.points[k].berth.traversal.edge != p.berth.traversal.edge
                    && other.points[k - 1].station == before && other.points[k + 1].station == after
            }
            if let audit = Self.answerAudit {
                audit.checked += 1
                audit.answersFromAStationsPoints += 1
                precondition(found == trafficAssignedSiding(plan, service: s, at: j),
                             "an assigned siding found from the points at a station is not what the scan of every point finds")
            }
            return found
        }
        for other in plan.services where other.train.id != service.train.id {
            for k in other.points.indices where k > 0 && k + 1 < other.points.count {
                let point = other.points[k]
                if point.station == p.station && point.berth.traversal.edge != p.berth.traversal.edge,
                   other.points[k - 1].station == before, other.points[k + 1].station == after { return true }
            }
        }
        return false
    }

    func trafficTrackDirections(_ service: TrafficService, at j: Int, berth: Berth) -> Set<TrackTraversal> {
        var directions: Set<TrackTraversal> = []
        let points = service.points, position = trafficDeparture(service, at: j, berth: berth)
        if j > 0 {
            let start = trafficDeparture(service, at: j - 1, berth: points[j - 1].berth)
            if let path = preferredTrafficPath(service, to: points[j], from: start, berth: berth) ?? trafficPath(from: start, toStation: points[j].station, length: service.train.length,
                                      berthPenalty: [:], edgePenalty: [:], only: berth) {
                directions.formUnion(trafficStretches(from: start, along: path).filter { $0.to > $0.from }.map(\.traversal))
            }
        }
        if j + 1 < points.count, let path = preferredTrafficPath(service, to: points[j + 1], from: position, berth: points[j + 1].berth) ?? trafficPath(from: position, toStation: points[j + 1].station, length: service.train.length,
                                                       berthPenalty: [:], edgePenalty: [:], only: points[j + 1].berth) {
            directions.formUnion(trafficStretches(from: position, along: path).filter { $0.to > $0.from }.map(\.traversal))
        }
        return directions
    }

    /// Decision 637: for each traversal, how many of `plan`'s services run
    /// it the other way (their ``trafficNominalDirections(_:)`` reversed),
    /// worked out once a plan. A service's opposite directions are those
    /// some other service runs the other way, less its own: those counted
    /// for more services than itself.
    func trafficOppositeCounts(_ plan: inout TrafficPlan) -> [TrackTraversal: Int] {
        if let known = plan.opposite { return known }
        var counts: [TrackTraversal: Int] = [:]
        for s in plan.services.indices {
            for t in Set(trafficNominalDirections(&plan, service: s).map(\.reversed)) { counts[t, default: 0] += 1 }
        }
        plan.opposite = counts
        return counts
    }

    /// Decision 637: ``trafficTrack(_:at:berth:)`` of service `s` of
    /// `plan`, kept in it (see ``TrafficParts/Kept``); at the first point,
    /// for a train standing at that berth, by where its body trails too.
    func keptTrafficTrack(_ plan: inout TrafficPlan, service s: Int, at j: Int, berth: Berth) -> TrafficTrack? {
        let id = plan.services[s].train.id
        guard plan.kept[id] != nil else { return trafficTrack(plan.services[s], at: j, berth: berth) }
        let standing = j == 0 && plan.services[s].train.position == .onEdge(berth.traversal, offset: berth.offset)
        let query = TrafficParts.KeptQuery(point: j, berth: berth, trail: standing ? plan.services[s].train.trailEdges : nil)
        if let known = plan.kept[id]?.tracks[query] { return known }
        let track: TrafficTrack?
        if standing {
            track = trafficTrack(plan.services[s], at: j, berth: berth)
        } else {
            let spec = trafficTrackSpec(plan.services[s], at: j, berth: berth)
            if let known = plan.trackSpecs[spec]?.track { track = known } else {
                track = trafficTrack(plan.services[s], at: j, berth: berth)
                plan.trackSpecs[spec, default: .init()].track = .some(track)
            }
        }
        plan.kept[id]?.tracks[query] = .some(track)
        return track
    }

    /// Decision 2543: what ``trafficTrack(_:at:berth:)`` and
    /// ``trafficTrackDirections(_:at:berth:)`` read of a service at point
    /// `j` besides the network and the lines, but for a train standing at
    /// its first: where it comes from and goes on to, and the line's chosen
    /// ways there, never whose train it is. The trains of a line run the
    /// same few ways through a station, and each searched for them again.
    func trafficTrackSpec(_ service: TrafficService, at j: Int, berth: Berth) -> TrafficTrackSpec {
        let points = service.points
        func turns(_ k: Int) -> Bool { points[k].calls && service.train.timetable[points[k].stop].reverses }
        func chosen(to k: Int) -> LineRoutePreference? {
            points[k].stop > 0 ? routePreference(for: service.train, from: points[k].stop - 1, to: points[k].stop) : nil
        }
        return TrafficTrackSpec(
            station: points[j].station, berth: berth, length: service.train.length,
            before: j > 0 ? .init(station: points[j - 1].station, berth: points[j - 1].berth, reverses: turns(j - 1),
                                  distance: points[j].distance, preference: chosen(to: j)) : nil,
            after: j + 1 < points.count ? .init(station: points[j + 1].station, berth: points[j + 1].berth, reverses: turns(j),
                                                distance: points[j + 1].distance, preference: chosen(to: j + 1)) : nil
        )
    }

    struct TrafficTrackSpec: Hashable {
        /// The way from the point before, or on to the point after: that
        /// point, whether the train turns round before setting off along
        /// it, its length, and the line's chosen way.
        struct Way: Hashable {
            var station: StationID
            var berth: Berth
            var reverses: Bool
            var distance: Int64
            var preference: LineRoutePreference?
        }
        var station: StationID
        var berth: Berth
        var length: Int64
        var before: Way?
        var after: Way?
    }
    /// What is kept for a ``TrafficTrackSpec``, each once asked for.
    struct TrafficTrackAnswers {
        var track: TrafficTrack??
        var directions: Set<TrackTraversal>?
    }

    /// ``trafficTrackDirections(_:at:berth:)`` of service `s` of `plan`,
    /// kept in it by what it reads (see ``TrafficTrackSpec``).
    private func specDirections(_ plan: inout TrafficPlan, service s: Int, at j: Int, berth: Berth) -> Set<TrackTraversal> {
        let spec = trafficTrackSpec(plan.services[s], at: j, berth: berth)
        if let known = plan.trackSpecs[spec]?.directions { return known }
        let directions = trafficTrackDirections(plan.services[s], at: j, berth: berth)
        plan.trackSpecs[spec, default: .init()].directions = directions
        return directions
    }

    /// Decision 637: ``trafficTrackDirections(_:at:berth:)`` of service `s`
    /// of `plan`, kept in it (see ``TrafficParts/Kept``).
    func keptTrackDirections(_ plan: inout TrafficPlan, service s: Int, at j: Int, berth: Berth) -> Set<TrackTraversal> {
        let id = plan.services[s].train.id
        guard plan.kept[id] != nil else { return trafficTrackDirections(plan.services[s], at: j, berth: berth) }
        let query = TrafficParts.KeptQuery(point: j, berth: berth)
        if let known = plan.kept[id]?.directions[query] { return known }
        let directions = specDirections(&plan, service: s, at: j, berth: berth)
        plan.kept[id]?.directions[query] = directions
        return directions
    }

    /// Decision 637: ``trafficStraightBerth(_:at:)`` of service `s` of
    /// `plan`, kept in it (see ``TrafficParts/Kept``).
    func keptStraightBerth(_ plan: inout TrafficPlan, service s: Int, at j: Int) -> Berth {
        let id = plan.services[s].train.id
        guard plan.kept[id] != nil else { return trafficStraightBerth(plan.services[s], at: j) }
        if let known = plan.kept[id]?.straight[j] { return known }
        let berth = trafficStraightBerth(plan.services[s], at: j)
        plan.kept[id]?.straight[j] = berth
        return berth
    }

    /// ``trafficNominalDirections(_:)`` of service `s`, kept in `plan` by
    /// what it reads (see ``TrafficParts/Nominal``); the network, the
    /// lines and keeping left do not change while it is kept.
    func trafficNominalDirections(_ plan: inout TrafficPlan, service s: Int) -> Set<TrackTraversal> {
        let service = plan.services[s]
        // Decision 637: kept by train too, so as not to hash the key.
        if let known = plan.kept[service.train.id]?.nominal { return known }
        let key = TrafficParts.Nominal(
            train: service.train.id, length: service.train.length, timetable: service.train.timetable,
            points: service.points.map { .init(station: $0.station, stop: $0.stop, calls: $0.calls, berth: $0.berth) }
        )
        let directions = plan.nominal[key] ?? service.points.indices.reduce(into: []) {
            $0.formUnion(specDirections(&plan, service: s, at: $1, berth: service.points[$1].berth))
        }
        plan.nominal[key] = directions
        if plan.kept[service.train.id] != nil { plan.kept[service.train.id]?.nominal = directions }
        return directions
    }

    func trafficNominalDirections(_ service: TrafficService) -> Set<TrackTraversal> {
        service.points.indices.reduce(into: []) { $0.formUnion(trafficTrackDirections(service, at: $1, berth: service.points[$1].berth)) }
    }

    /// Source reachability of blocked-track masks. Reject if *any* choice
    /// of the peers' known routes can cover all candidates. Bounds are
    /// inclusive; earlier planned dwell wins (arrival, then train ID).
    ///
    /// Decision 1235 (TICK-PERF-2): with the plan's points by station
    /// (`index`), only the peers' points at this station are gone
    /// through, in the order the scan of every point of every service
    /// goes in; without one, the scan below.
    func overtakeTrackFree(_ plan: inout TrafficPlan, service s: Int, at j: Int, departure: Int64, index: TrafficPointIndex?) -> Bool {
        guard let index else { return overtakeTrackFree(&plan, service: s, at: j, departure: departure) }
        let free = indexedOvertakeTrackFree(&plan, service: s, at: j, departure: departure, index: index)
        if let audit = Self.answerAudit {
            audit.checked += 1
            audit.answersFromAStationsPoints += 1
            // The scan of every point, with the tracks and the moves the
            // plan now keeps (each checked against its own scan when it
            // was kept): what is checked here is which points are gone
            // through, and in what order.
            var copy = plan
            precondition(free == overtakeTrackFree(&copy, service: s, at: j, departure: departure),
                         "an overtake's track found free from the points at a station is not what the scan of every point finds")
        }
        return free
    }

    private func indexedOvertakeTrackFree(_ plan: inout TrafficPlan, service s: Int, at j: Int, departure: Int64, index: TrafficPointIndex) -> Bool {
        let point = plan.services[s].points[j], id = plan.services[s].train.id
        let tracks = trafficOvertakeTracks(&plan, service: s, at: j, index: index)
        guard !tracks.isEmpty, tracks.count <= 30 else { return false }
        let lo = Self.saturating(GameTime(seconds: point.arrival), plus: -30).seconds
        let hi = Self.saturating(GameTime(seconds: departure), plus: 30).seconds
        var reach: Set<UInt32> = [0]
        let full = (UInt32(1) << tracks.count) - 1
        for found in index.points(at: point.station) where found.service != s {
            let other = found.service, k = found.point
            let p = plan.services[other].points[k]
            guard p.departure >= lo, p.arrival <= hi else { continue }
            let peer = plan.services[other].train.id
            if plan.waits.contains(where: { $0.kind == .overtake && $0.train == peer && $0.station == p.station && $0.stop == p.stop && $0.cycle == p.cycle }) {
                if p.arrival < point.arrival || (p.arrival == point.arrival && peer < id) { return false }
                continue
            }
            let moves = trafficMoves(&plan, service: other, at: k, index: index)
            guard !moves.isEmpty else { return false }
            var next: Set<UInt32> = []
            for move in moves {
                var mask: UInt32 = 0
                for i in tracks.indices where network.fouls(tracks[i].body, move.route) { mask |= UInt32(1) << i }
                for prior in reach { next.insert(prior | mask) }
            }
            reach = next
            if reach.contains(full) { return false }
        }
        return !reach.contains(full)
    }

    func overtakeTrackFree(_ plan: inout TrafficPlan, service s: Int, at j: Int, departure: Int64) -> Bool {
        let service = plan.services[s], point = service.points[j]
        let tracks = trafficOvertakeTracks(&plan, service: s, at: j)
        guard !tracks.isEmpty, tracks.count <= 30 else { return false }
        let lo = Self.saturating(GameTime(seconds: point.arrival), plus: -30).seconds
        let hi = Self.saturating(GameTime(seconds: departure), plus: 30).seconds
        var reach: Set<UInt32> = [0]
        let full = (UInt32(1) << tracks.count) - 1
        for other in plan.services.indices where other != s {
            for k in plan.services[other].points.indices {
                let peer = plan.services[other], p = peer.points[k]
                guard p.station == point.station, p.departure >= lo, p.arrival <= hi else { continue }
                if plan.waits.contains(where: { $0.kind == .overtake && $0.train == peer.train.id && $0.station == p.station && $0.stop == p.stop && $0.cycle == p.cycle }) {
                    if p.arrival < point.arrival || (p.arrival == point.arrival && peer.train.id < service.train.id) { return false }
                    continue
                }
                let moves = trafficMoves(&plan, service: other, at: k)
                guard !moves.isEmpty else { return false }
                var next: Set<UInt32> = []
                for move in moves {
                    var mask: UInt32 = 0
                    for i in tracks.indices where network.fouls(tracks[i].body, move.route) { mask |= UInt32(1) << i }
                    for prior in reach { next.insert(prior | mask) }
                }
                reach = next
                if reach.contains(full) { return false }
            }
        }
        return !reach.contains(full)
    }
    /// motion.sidingsFor / attachOvertakePeers: use a stop whose entire
    /// body clears every peer's bound station route in the padded window.
    /// This is a preference: inability to take it returns to V1/V2.
    func scheduledBerthPath(_ train: Train, from start: TrainPosition, target: StationID, stop: Int,
                            normal: TrainPath, plan: TrafficPlan,
                            berthPenalty: [Berth: Int64], edgePenalty: [TrackEdgeID: Int64]) -> TrainPath? {
        var memo = DirectionMemo()
        return scheduledBerthPath(train, from: start, target: target, stop: stop, normal: normal, plan: plan,
                                  berthPenalty: berthPenalty, edgePenalty: edgePenalty, memo: &memo)
    }

    /// ``scheduledBerthPath(_:from:target:stop:normal:plan:berthPenalty:edgePenalty:)``
    /// with what the other trains and the lines are planned along taken
    /// from `memo` (decision 1235, TICK-PERF-2). It was worked out with a
    /// memo of its own each time: every other train's way on and every
    /// line's plan searched for again, for each departure with an overtake
    /// ahead of it, at every step it was kept (a fifth of a tick of Taiwan
    /// bought whole at 08:00). Each is a pure answer of what `memo` keeps
    /// it by (the train as it is, the plan, the network and the lines,
    /// which do not change within a memo; see
    /// ``opposingParts(for:memo:)``), so the step's memo gives the
    /// answers a new one works out. The traversals the way may not run
    /// along are asked one at a time (see ``berthOpposingParts(for:memo:)``),
    /// as ``alternativeRoute(of:to:avoiding:keepingNoWay:memo:)`` asks
    /// them (decision 1038), not gathered into one set for every search.
    func scheduledBerthPath(_ train: Train, from start: TrainPosition, target: StationID, stop: Int,
                            normal: TrainPath, plan: TrafficPlan,
                            berthPenalty: [Berth: Int64], edgePenalty: [TrackEdgeID: Int64], memo: inout DirectionMemo) -> TrainPath? {
        guard let wait = plan.waits.first(where: { $0.kind == .overtake && $0.train == train.id && $0.station == target && $0.stop == stop }),
              let s = plan.services.firstIndex(where: { $0.train.id == train.id }),
              let j = plan.services[s].points.firstIndex(where: { $0.station == target && $0.stop == stop && $0.cycle == wait.cycle }) else {
            return trafficPath(from: start, toStation: target, length: train.length, berthPenalty: berthPenalty, edgePenalty: edgePenalty)
        }
        var local = plan
        let tracks = trafficOvertakeTracks(&local, service: s, at: j)
        let p = plan.services[s].points[j]
        let lo = Self.saturating(GameTime(seconds: p.arrival), plus: -30).seconds
        let hi = Self.saturating(wait.departure, plus: 30).seconds
        var avoid: Set<TrackResource> = []
        for peer in plan.services where peer.train.id != train.id {
            for k in peer.points.indices {
                let v = peer.points[k]
                guard v.station == target, v.departure >= lo, v.arrival <= hi else { continue }
                // motion.servedFirst: an earlier dwell selects first;
                // considering a later dwell's route would make them wait
                // for each other's choice of siding.
                if plan.waits.contains(where: { $0.kind == .overtake && $0.train == peer.train.id && $0.station == target && $0.stop == v.stop && $0.cycle == v.cycle }),
                   v.arrival > p.arrival || (v.arrival == p.arrival && peer.train.id > train.id) { continue }
                // Decision 526: a train passing through keeps to the
                // straight way at a station where one waits for it.
                var berth = v.calls ? v.berth : trafficStraightBerth(peer, at: k)
                if k == 0, peer.train.execution?.stop == 0, isStopped(peer.train, at: target),
                   case .onEdge(let run, let offset)? = peer.train.position { berth = Berth(traversal: run, offset: offset) }
                guard let move = trafficTrack(peer, at: k, berth: berth) else { return nil }
                avoid.formUnion(move.route)
            }
        }
        // `normal` sets off from `start`, where a reversing stop has turned
        // the train round.
        var candidate = train
        candidate.position = start
        follow(normal, &candidate)
        let eligible = Set(tracks.filter { !network.fouls($0.body, avoid) }.map(\.berth))
        // Decision 1235: a traversal is one of
        // ``opposingServiceTraversals(for:memo:)`` when some part runs it
        // the other way and it is none of the candidate's default ways:
        // that set is every part's traversals turned round, less the
        // default ways, and turning round twice gives the traversal back.
        let parts = berthOpposingParts(for: candidate, memo: &memo)
        let forbids = { (traversal: TrackTraversal) -> Bool in
            !parts.defaultWays.contains(traversal) && parts.directions.contains { $0.contains(traversal.reversed) }
        }
        // One search across all safe berths retains V3's generalized costs
        // and route-level tie order; geometric distance alone is insufficient.
        let chosen = trafficPath(from: start, toStation: target, length: train.length,
                                 berthPenalty: berthPenalty, edgePenalty: edgePenalty,
                                 eligible: eligible, forbids: forbids)
        if let audit = Self.answerAudit {
            audit.checked += 1
            audit.berthPathsWithTheStepMemo += 1
            var fresh = DirectionMemo()
            let forbidden = opposingServiceTraversals(for: candidate, memo: &fresh)
            let worked = trafficPath(from: start, toStation: target, length: train.length,
                                     berthPenalty: berthPenalty, edgePenalty: edgePenalty,
                                     eligible: eligible, forbidden: forbidden)
            precondition(worked == chosen, "a scheduled berth path found with the step's memo is not the path worked out again")
        }
        return chosen
    }

}
