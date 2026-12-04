// Decision 1139 (ROUTE-BLOCK-REASON): why a train of a line cannot drive
// a leg that decision 1050 found broken. Decision 1050 told the player
// which leg, and only "check that the track joins up"; this works out
// which of the ways a leg is lost in this game it is, and where, so the
// line's page can say what to do and take the camera there.
//
// The reasons are only those the route search (``GameWorld/path(from:toStation:length:)``)
// can fail for on a line's journey: the station has no platform, no track
// joins the two stations' platforms, the only track is closed (decision
// 716) or runs through a depot's sidings (decision 209), the train stops
// on a platform track that does not lead on, it would have to turn round
// at the call without traffic control, or the track joins only by
// reversing where a train does not (a junction facing the other way).
// A train longer than a platform (decision 284), on track of another gauge
// (decision 970) or another system (decision 951) is not a broken leg:
// a line's journey is planned for a train of no length on any track, and
// those have their own rules and words (the train's status, the
// assignment's error). Derived from the map on every query, never saved.

/// Why no train of a line drives one of its legs (decision 1139).
public enum LineBlockReason: Hashable, Sendable {
    /// The station has no platform on the track, so no train stops there.
    case noPlatform(StationID)
    /// No track joins a platform of the leg's first station to one of its
    /// last, however a train went.
    case notJoined
    /// Track joins them only over this edge or others closed to trains
    /// (decision 716): the lowest numbered such edge next to the track
    /// still open from the first station.
    case closedTrack(TrackEdgeID)
    /// Track joins them only through the sidings of this depot, which a
    /// train going anywhere else keeps off (decision 209).
    case throughDepot(StationID)
    /// The platform track the train stops on at the first station does not
    /// lead to the last; another platform of the station does.
    case platformDoesNotLeadOn
    /// From where the train stops at the first station, it reaches the
    /// last only by turning round there, which a train does at a call only
    /// with traffic control on.
    case turnsRoundWithoutTrafficControl
    /// Track joins them, but only by reversing on the way, where no train
    /// does: a junction faces the other way.
    case facesTheOtherWay
    /// None of these: the leg has a way, but no run over it can be planned.
    case other
}

/// A broken leg of a line and why (decision 1139).
public struct LineBlock: Hashable, Sendable {
    /// The leg, as ``LineDrivenParts/broken`` has it.
    public let leg: LineDrivenParts.Leg
    public let reason: LineBlockReason

    public init(leg: LineDrivenParts.Leg, reason: LineBlockReason) {
        self.leg = leg
        self.reason = reason
    }
}

extension GameWorld {
    /// Each leg of line `id`'s own service, or of its pattern at index
    /// `pattern`, that no train can drive (``lineDrivenParts(_:pattern:)``),
    /// in the same order, with why (decision 1139); empty when the whole
    /// service can be driven, `nil` when the line or pattern does not
    /// exist.
    ///
    /// Checked in this order: a station of the leg without a platform (its
    /// last, then its first); a way from where the train came in (or turned
    /// round there, under traffic control) that no run can be planned on;
    /// a way from another berth of the first station (another platform, or
    /// turning round without traffic control); then, whichever way a train
    /// went, whether any track joins the two stations' platforms at all,
    /// any open track, any open track off other depots' sidings, and if so
    /// a junction faces the other way.
    ///
    /// Pure. Costs, beyond ``lineDrivenParts(_:pattern:)``, a few route
    /// searches a broken leg and a walk of the track it joins.
    public func lineBlocks(_ id: LineID, pattern: Int? = nil) -> [LineBlock]? {
        lineBlockedParts(id, pattern: pattern)?.blocks
    }

    /// ``lineDrivenParts(_:pattern:)`` and ``lineBlocks(_:pattern:)``
    /// together, the line driven once.
    public func lineBlockedParts(_ id: LineID, pattern: Int? = nil) -> (parts: LineDrivenParts, blocks: [LineBlock])? {
        guard let line = line(id: id), let service = line.service(pattern) else { return nil }
        let (parts, arrivals) = drivenParts(of: line, service: service)
        let routes = line.routes(ofService: service)
        let blocks = parts.broken.map { leg in
            LineBlock(leg: leg, reason: blockReason(line, leg: leg, arrival: arrivals[leg], routes: routes))
        }
        return (parts, blocks)
    }

    private func blockReason(_ line: ServiceLine, leg: LineDrivenParts.Leg, arrival: TrainPlacement?, routes: [LineRoutePreference]) -> LineBlockReason {
        guard line.stops.indices.contains(leg.from), line.stops.indices.contains(leg.to) else { return .other }
        let first = line.stops[leg.from], last = line.stops[leg.to]
        for station in [last, first] where network.platforms(of: station).isEmpty {
            return .noPlatform(station)
        }
        func drives(from placement: TrainPlacement) -> Bool {
            linePath(line, from: leg.from, to: leg.to, start: placement.position, length: placement.length, routes: routes) != nil
        }
        if let arrival {
            if drives(from: arrival) || isTrafficControlEnabled && drives(from: turnedRound(arrival)) { return .other }
            let berths = berths(of: first, length: 0).map { TrainPlacement(position: .onEdge($0.traversal, offset: $0.offset), trailEdges: [], length: 0) }
            if berths.contains(where: drives) {
                return !isTrafficControlEnabled && drives(from: turnedRound(arrival)) ? .turnsRoundWithoutTrafficControl : .platformDoesNotLeadOn
            }
        }
        let from = Set(network.platforms(of: first).map(\.edge))
        let to = Set(network.platforms(of: last).map(\.edge))
        guard !joinedTrack(from: from, excluding: []).reached.isDisjoint(with: to) else { return .notJoined }
        let closed = Set(network.edges.lazy.map(\.id).filter { self.network.isClosed($0) || self.network.isClosing($0) })
        let open = joinedTrack(from: from, excluding: closed)
        guard !open.reached.isDisjoint(with: to) else {
            return open.blockedBy.min().map(LineBlockReason.closedTrack) ?? .notJoined
        }
        let depotPlatforms = network.platforms.filter { station(id: $0.station)?.isDepot == true && !from.contains($0.edge) && !to.contains($0.edge) }
        let sidings = Set(depotPlatforms.map(\.edge))
        let offSidings = joinedTrack(from: from, excluding: closed.union(sidings))
        guard !offSidings.reached.isDisjoint(with: to) else {
            let siding = offSidings.blockedBy.subtracting(closed).min()
            return depotPlatforms.first { $0.edge == siding }.map { .throughDepot($0.station) } ?? .notJoined
        }
        return .facesTheOtherWay
    }

    /// The edges joined to `start`, by way of the switches a train can run
    /// through (a node's ``TrackNodeEnd/exits``) whichever way it went,
    /// keeping off `excluded`; and the edges of `excluded` it came to.
    private func joinedTrack(from start: Set<TrackEdgeID>, excluding excluded: Set<TrackEdgeID>) -> (reached: Set<TrackEdgeID>, blockedBy: Set<TrackEdgeID>) {
        var reached = start
        var blocked = Set<TrackEdgeID>()
        var queue = Array(start)
        while let id = queue.popLast() {
            guard let edge = network.edge(id) else { continue }
            for nodeID in [edge.from, edge.to] {
                guard let node = network.node(nodeID) else { continue }
                // Each switch's way from this edge, and to it.
                var joined = node.end(of: id)?.exits ?? []
                joined += node.ends.filter { $0.exits.contains(id) }.map(\.edge)
                for next in joined where !reached.contains(next) {
                    if excluded.contains(next) {
                        blocked.insert(next)
                    } else {
                        reached.insert(next)
                        queue.append(next)
                    }
                }
            }
        }
        return (reached, blocked)
    }
}
