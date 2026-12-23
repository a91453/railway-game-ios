// Route reservation (Phase 4.6 Stage T, ARCHITECTURE decision 32): following (Stage U2, decision 56).
// Moved from RouteReservation.swift unchanged (decision 910); the overview
// of route reservation is at the top of that file.

extension GameWorld {
    // MARK: - Following (Stage U2)

    /// How far short of the track the trains ahead hold a following train's
    /// authority ends (Stage U2): 25,600 units, 400 m, the Railway
    /// reference's `BLOCK_GAP_KM` (`index.html`), the distance it keeps a
    /// following train behind the one ahead on the same line.
    public static let followingGap: Int64 = 25_600

    /// The track `train` needs to go on `distance` along its route from
    /// where its head is (see ``routeStretches(of:)``): what it stands on,
    /// what its head passes over in that distance, and every junction all
    /// that comes close enough to foul. The whole route's is its route
    /// envelope (see ``routeEnvelope(of:)``).
    func authorityEnvelope(of train: Train, to distance: Int64) -> Set<TrackResource> {
        authorityEnvelope(authorityEnvelopes(of: train), to: distance)
    }

    /// ``authorityEnvelope(of:to:)`` of one train, to be asked at many
    /// distances: what does not depend on the distance is worked out once.
    /// The envelope to a distance is the base, the track of the stretches
    /// before the one it ends in whole (what each covers and the junctions
    /// it fouls), and that one as far as it goes.
    struct AuthorityEnvelopes {
        /// The train's route stretches (see ``routeStretches(of:)``).
        let stretches: [TrackStretch]
        /// How far from the head each stretch ends (saturating).
        let ends: [Int64]
        /// What the train stands on and the junctions its body fouls (a
        /// resource may be listed twice).
        let base: [TrackResource]

        /// The length of the route (see ``GameWorld/routeLength(of:)``).
        var length: Int64 { ends.last ?? 0 }
    }

    func authorityEnvelopes(of train: Train) -> AuthorityEnvelopes {
        authorityEnvelopes(of: train, along: routeStretches(of: train).stretches)
    }

    /// ``authorityEnvelopes(of:)`` with `train`'s route stretches already
    /// worked out.
    func authorityEnvelopes(of train: Train, along stretches: [TrackStretch]) -> AuthorityEnvelopes {
        let body = bodyStretches(of: train)
        let base = resources(covering: body) + foulingNodes(covering: body)
        var ends: [Int64] = []
        var end: Int64 = 0
        for stretch in stretches {
            let (sum, overflow) = end.addingReportingOverflow(stretch.to - stretch.from)
            end = overflow ? .max : sum
            ends.append(end)
        }
        return AuthorityEnvelopes(stretches: stretches, ends: ends, base: base)
    }

    /// The stretch the envelope to `distance` ends in (see
    /// ``authorityEnvelope(_:to:)``), its index, and how far into it the
    /// envelope goes: the first stretch always, even for no distance.
    /// - Precondition: `envelopes` has a stretch.
    func authorityEnd(_ envelopes: AuthorityEnvelopes, to distance: Int64) -> (index: Int, part: TrackStretch) {
        let index = envelopes.ends.firstIndex { distance <= $0 } ?? envelopes.stretches.count - 1
        let stretch = envelopes.stretches[index]
        let start = index == 0 ? 0 : envelopes.ends[index - 1]
        let length = min(stretch.to - stretch.from, max(distance - start, 0))
        return (index, TrackStretch(traversal: stretch.traversal, from: stretch.from, to: stretch.from + length))
    }

    /// ``authorityEnvelope(of:to:)`` from `envelopes`: the stretches before
    /// the one `distance` ends in whole, and that one as far as it goes
    /// (the first always, even for no distance).
    func authorityEnvelope(_ envelopes: AuthorityEnvelopes, to distance: Int64) -> Set<TrackResource> {
        var resources = Set(envelopes.base)
        guard !envelopes.stretches.isEmpty else { return resources }
        let end = authorityEnd(envelopes, to: distance)
        let stretches = Array(envelopes.stretches[..<end.index]) + [end.part]
        resources.formUnion(self.resources(covering: stretches))
        resources.formUnion(foulingNodes(covering: stretches))
        return resources
    }

    /// `reservation`, a following train's, with its envelope to `distance`
    /// (see ``authorityEnvelope(_:to:)``) added, in resource order without
    /// repeats: `Set(reservation).union(authorityEnvelope(envelopes, to:
    /// distance)).sorted()`. `held` is its authority (see
    /// ``authority(of:)``) and `envelopes` the envelopes it was found
    /// from: beyond 0 the reservation holds the envelope to `held` already,
    /// and the track of stretches is the track of their parts point by
    /// point (see ``resources(covering:)``), so only the base and the track
    /// from `held` on are gathered, and merged in beside the reservation.
    /// A reservation out of order is gathered whole, as before.
    func reservation(_ reservation: [TrackResource], extending envelopes: AuthorityEnvelopes, from held: Int64, to distance: Int64) -> [TrackResource] {
        let ordered = zip(reservation, reservation.dropFirst()).allSatisfy { $0 < $1 }
        guard ordered, !envelopes.stretches.isEmpty, envelopes.length < .max, held >= 0, held < distance else {
            return Set(reservation).union(authorityEnvelope(envelopes, to: distance)).sorted()
        }
        let first = authorityEnd(envelopes, to: held).index
        let end = authorityEnd(envelopes, to: distance)
        var pieces: [TrackStretch] = []
        for index in first...end.index {
            let stretch = index == end.index ? end.part : envelopes.stretches[index]
            let start = index == 0 ? 0 : envelopes.ends[index - 1]
            let from = min(stretch.from + max(0, held - start), stretch.to)
            pieces.append(TrackStretch(traversal: stretch.traversal, from: from, to: stretch.to))
        }
        let added = Set(envelopes.base + resources(covering: pieces) + foulingNodes(covering: pieces)).sorted()
        var merged: [TrackResource] = []
        merged.reserveCapacity(reservation.count + added.count)
        var (i, j) = (0, 0)
        while i < reservation.count, j < added.count {
            if reservation[i] < added[j] {
                merged.append(reservation[i])
                i += 1
            } else if added[j] < reservation[i] {
                merged.append(added[j])
                j += 1
            } else {
                merged.append(reservation[i])
                i += 1
                j += 1
            }
        }
        merged += reservation[i...]
        merged += added[j...]
        return merged
    }

    /// Whether the envelope to `distance` (see ``authorityEnvelope(_:to:)``)
    /// is clear, as ``longestAuthority(_:from:clearBase:clear:)`` asks it.
    func isAuthority(_ envelopes: AuthorityEnvelopes, to distance: Int64, clearBase: Bool, clear: (TrackStretch) -> Bool) -> Bool {
        guard clearBase, !envelopes.stretches.isEmpty else { return clearBase }
        let end = authorityEnd(envelopes, to: distance)
        return envelopes.stretches[..<end.index].allSatisfy(clear) && clear(end.part)
    }

    /// ``isAuthority(_:to:clearBase:clear:)``, knowing how many of the first
    /// stretches are clear whole.
    func isAuthority(
        _ envelopes: AuthorityEnvelopes, to distance: Int64, clear: (TrackStretch) -> Bool, clearBase: Bool, leading: Int
    ) -> Bool {
        guard clearBase, !envelopes.stretches.isEmpty else { return clearBase }
        let end = authorityEnd(envelopes, to: distance)
        guard end.index <= leading else { return false }
        return clear(end.part)
    }

    /// The longest distance from `low` to the end of the route whose
    /// envelope (see ``authorityEnvelope(_:to:)``) is clear, found by
    /// halving: `low` when no longer one is. `clearBase` is whether the
    /// base is clear, and `clear` whether the track of a stretch is (what
    /// it covers and the junctions it fouls). Being clear must hold of a set
    /// of track exactly when it holds of each part of it (as "held by the
    /// reservation" and "fouling nothing blocked" do), so each envelope is
    /// tried a part at a time (the base, the whole stretches before its
    /// end, and the part of the last), and never gathered.
    func longestAuthority(_ envelopes: AuthorityEnvelopes, from low: Int64, clearBase: Bool, clear: (TrackStretch) -> Bool) -> Int64 {
        longestAuthority(envelopes, from: low, upTo: nil, clearBase: clearBase, startLeading: 0, clear: clear)
    }

    /// Decision 1199 (TICK-PERF): ``longestAuthority(_:from:clearBase:clear:)``
    /// bounded by `limit` (when given) and starting the whole-stretch scan at
    /// `startLeading` (when stretches before it are already known clear).
    /// Once the first non-clear stretch `leading` is found, the search is
    /// narrowed to that single stretch `[max(low, start), min(maxHigh, end)]`,
    /// avoiding repeated binary searches across unrelated stretches.
    func longestAuthority(
        _ envelopes: AuthorityEnvelopes, from low: Int64, upTo limit: Int64?, clearBase: Bool,
        startLeading: Int, clear: (TrackStretch) -> Bool
    ) -> Int64 {
        guard clearBase else { return low }
        let maxHigh = limit.map { min(envelopes.length, $0) } ?? envelopes.length
        guard low < maxHigh, !envelopes.stretches.isEmpty else { return low }
        // The stretches from the first that are clear whole.
        var leading = startLeading
        while leading < envelopes.stretches.count {
            if leading > 0, envelopes.ends[leading - 1] >= maxHigh { return maxHigh }
            if !clear(envelopes.stretches[leading]) { break }
            leading += 1
        }
        if leading == envelopes.stretches.count { return maxHigh }
        let stretchStart = leading == 0 ? 0 : envelopes.ends[leading - 1]
        if stretchStart >= maxHigh { return maxHigh }
        let stretchEnd = envelopes.ends[leading]
        var lower = max(low, stretchStart)
        let upperCap = (stretchEnd < .max && stretchEnd > stretchStart) ? stretchEnd - 1 : stretchEnd
        var upper = min(maxHigh, upperCap)
        if lower >= upper { return lower }
        let stretch = envelopes.stretches[leading]
        let stretchLen = stretch.to - stretch.from
        while lower < upper {
            let middle = lower + (upper - lower + 1) / 2
            let partLen = min(stretchLen, max(middle - stretchStart, 0))
            if clear(TrackStretch(traversal: stretch.traversal, from: stretch.from, to: stretch.from + partLen)) {
                lower = middle
            } else {
                upper = middle - 1
            }
        }
        return lower
    }

    /// Whether `reservation` holds all the track of `stretch` (see
    /// ``resources(covering:)`` and ``foulingNodes(covering:)``), asked of
    /// the stretch on its edge rather than of each of its spans listed.
    func reserves(_ reservation: ReservedTrack, all stretch: TrackStretch, foulingEnds: [UInt8]? = nil) -> Bool {
        let id = stretch.traversal.edge
        guard let edgeIndex = network.edgeIndex(id) else { return true }
        let edge = network.edges[edgeIndex]
        let length = edge.length
        let forward = stretch.traversal.direction == .forward
        if stretch.from == 0, !reservation.contains(.node(forward ? edge.from : edge.to)) { return false }
        if stretch.to == length, !reservation.contains(.node(forward ? edge.to : edge.from)) { return false }
        let (low, high) = forward ? (stretch.from, stretch.to) : (length - stretch.to, length - stretch.from)
        let hasTable = foulingEnds?.count == network.edges.count
        if low < RailwayNetwork.junctionZone {
            let foulsFrom = hasTable ? (foulingEnds![edgeIndex] & 1) != 0 : isFoulingEnd(of: id, at: edge.from)
            if foulsFrom, !reservation.contains(.node(edge.from)) { return false }
        }
        if length - high < RailwayNetwork.junctionZone {
            let foulsTo = hasTable ? (foulingEnds![edgeIndex] & 2) != 0 : isFoulingEnd(of: id, at: edge.to)
            if foulsTo, !reservation.contains(.node(edge.to)) { return false }
        }
        let spans = network.spans(of: id, length: length)
        return reservation.containsAll(spans, from: low, to: high, length: length)
    }

    /// The reservation-held test of a stretch for a following train (see
    /// ``authority(of:)``) and the blocked test for one that would take
    /// more (see ``blockedTrack(except:)``): each asks a stretch whole.
    func clearOfBlocked(_ blocked: BlockedTrack, foulingEnds: [UInt8]? = nil) -> (base: ([TrackResource]) -> Bool, stretch: (TrackStretch) -> Bool) {
        // Decision 379: the first captures the network alone, not the
        // whole world, which each closure copied.
        // Decision 1199: test each stretch directly against `blocked` without
        // allocating a temporary `TrackCover` per stretch.
        let network = network
        return ({ !network.fouls($0, blocked.contains) }, { !blocked.blocks($0, in: network, foulingEnds: foulingEnds) })
    }

    /// How far along its route `train` has world units of its route
    /// envelope's length (see ``routeStretches(of:)``).
    func routeLength(of train: Train) -> Int64 {
        var left: Int64 = 0
        for stretch in routeStretches(of: train).stretches {
            let (sum, overflow) = left.addingReportingOverflow(stretch.to - stretch.from)
            left = overflow ? .max : sum
        }
        return left
    }

    /// How far `train`'s head may go on along its route under traffic
    /// control (its movement authority, Stage U2), or `nil` when it may go
    /// all the way: its reservation holds its whole route envelope, or
    /// traffic control is off, or it has no route. A train that follows
    /// another holds its route only part of the way: as far as the track
    /// its reservation holds it to (see ``authorityEnvelope(of:to:)``).
    /// Derived from the reservation, never saved.
    func authorityLeft(of train: Train) -> Int64? {
        authority(of: train)?.left
    }

    /// ``authorityLeft(of:)`` of a train that follows another, with the
    /// envelopes it was found from (see ``authorityEnvelopes(of:)``); `nil`
    /// for any other train.
    func authority(of train: Train) -> (left: Int64, envelopes: AuthorityEnvelopes)? {
        guard isTrafficControlEnabled, !train.reservation.isEmpty else { return nil }
        return authority(of: train, reserved: ReservedTrack(train.reservation))
    }

    /// ``authority(of:)`` knowing its reservation as a ``ReservedTrack``.
    func authority(of train: Train, reserved reservation: ReservedTrack, foulingEnds: [UInt8]? = nil) -> (left: Int64, envelopes: AuthorityEnvelopes)? {
        let route = routeStretches(of: train)
        // A reservation that holds where the route ends holds all of it: a
        // following train's ends at least ``followingGap`` short of that.
        guard let last = route.stretches.last,
              !reservesPoint(reservation, on: last.traversal, at: last.to),
              route.moves
        else { return nil }
        // Its route envelope (see ``routeEnvelope(of:)``) is the base and
        // the track of every stretch together: a reservation holding all of
        // them holds the whole route.
        let envelopes = authorityEnvelopes(of: train, along: route.stretches)
        let holdsBase = envelopes.base.allSatisfy(reservation.contains)
        let holds = { (stretch: TrackStretch) in reserves(reservation, all: stretch, foulingEnds: foulingEnds) }
        var leading = 0
        if holdsBase {
            while leading < envelopes.stretches.count, holds(envelopes.stretches[leading]) {
                leading += 1
            }
            if leading == envelopes.stretches.count { return nil }
        }
        // The longest distance whose track the reservation holds.
        return (longestAuthority(envelopes, from: 0, upTo: nil, clearBase: holdsBase, startLeading: leading, clear: holds), envelopes)
    }

    /// Decision 1199 (TICK-PERF): whether `reservation` holds every resource
    /// covering the single point `point` along `traversal` (exact equivalent of
    /// `resources(covering: [TrackStretch(traversal: traversal, from: point, to: point)]).allSatisfy(reservation.contains)`
    /// without allocating an array or scanning all spans of the edge).
    private func reservesPoint(_ reservation: ReservedTrack, on traversal: TrackTraversal, at point: Int64) -> Bool {
        guard let edge = network.ends(ofEdge: traversal.edge) else { return true }
        let forward = traversal.direction == .forward
        if point == 0, !reservation.contains(.node(forward ? edge.from : edge.to)) { return false }
        if point == edge.length, !reservation.contains(.node(forward ? edge.to : edge.from)) { return false }
        let chainage = forward ? point : edge.length - point
        guard chainage > 0 && chainage < edge.length else { return true }
        let spans = network.spans(of: traversal.edge, length: edge.length)
        var (low, high) = (0, spans.count)
        while low < high {
            let mid = (low + high) / 2
            if spans[mid].end < chainage { low = mid + 1 } else { high = mid }
        }
        while low < spans.count, spans[low].start <= chainage {
            if !reservation.contains(.span(spans[low])) { return false }
            low += 1
        }
        return true
    }

    /// Whether `train` follows another (Stage U2): under traffic control
    /// its reservation holds its route only part of the way. Only a
    /// service's departure takes a route part of the way, but a train
    /// whose service is stopped on the way keeps its path and its
    /// reservation, and so goes on following.
    func isFollowing(_ train: Train) -> Bool {
        authorityLeft(of: train) != nil
    }

    /// ``authority(of:)`` kept in `memo`, by the train as it is: it depends
    /// on nothing else but the network and traffic control, which do not
    /// change within one memo. A few of each train's last values are kept
    /// (the steps of an advance ask of the trains as they would have moved
    /// on, between questions of the trains as they are).
    func authority(of train: Train, memo: inout DirectionMemo) -> (left: Int64, envelopes: AuthorityEnvelopes)? {
        guard isTrafficControlEnabled, !train.reservation.isEmpty else { return nil }
        let key = DirectionMemo.AuthorityKey(train)
        if let known = memo.authorities[train.id]?.first(where: { $0.key == key }) { return known.authority }
        let foulingEnds = foulingEndsTable(memo: &memo.paths)
        let authority = authority(of: train, reserved: reservedTrack(of: train, memo: &memo), foulingEnds: foulingEnds)
        var known = memo.authorities[train.id] ?? []
        known.insert((key, authority), at: 0)
        if known.count > 4 { known.removeLast() }
        memo.authorities[train.id] = known
        return authority
    }

    /// ``isFollowing(_:)`` kept in `memo` (see ``authority(of:memo:)``).
    func isFollowing(_ train: Train, memo: inout DirectionMemo) -> Bool {
        authority(of: train, memo: &memo) != nil
    }

    /// What following `train` (Stage U2) still needs and does not hold:
    /// `route` is its whole route envelope, `waiting` the part of it no
    /// train holds (see ``held(_:)``). No other train may take track it
    /// waits for, unless that train holds track of its route itself: one
    /// of the trains ahead, which it follows. `nil` for a train that does
    /// not follow another.
    func claim(of train: Train) -> (route: Set<TrackResource>, waiting: Set<TrackResource>)? {
        guard !blockSections, isFollowing(train) else { return nil }
        let route = routeEnvelope(of: train).resources
        var waiting = route
        for other in trains where other.id != train.id && other.position != nil {
            waiting.subtract(held(other))
        }
        return (route, waiting)
    }

    /// `candidate`, a service about to set off along a route other trains
    /// hold some of, following them (Stage U2): with a reservation of its
    /// route as far as ``followingGap`` short of the first track another
    /// train holds (see ``holder(of:except:)``), or `nil` if it may not
    /// follow them, or that leaves it no way to go.
    ///
    /// Every train holding, fouling or waiting for its route must lead
    /// the way (see ``isLeading(_:onto:for:memo:)``). On the last departure
    /// attempt with block sections, it may also follow a service dwelling
    /// at a platform if that service will continue without turning round.
    ///
    /// `route` is asked a resource at a time (see ``TrackCover``), and
    /// `memo` keeps the trains' holders.
    /// With `limit` (decision 294) it never reaches beyond that. Decision
    /// 636: it is `nil` too when the train would stand on track its line
    /// runs only the other way where the reservation ends
    /// (``standsAgainstTheLine(_:_:authority:memo:)``).
    func followingAuthority(
        of candidate: Train, route: TrackCover, limit: Int64 = .max,
        envelopes precomputed: AuthorityEnvelopes? = nil, advancingBehindStanding: Bool = false, memo: inout DirectionMemo
    ) -> Train? {
        let holders = trackHolders(memo: &memo)
        let holding = holders.holding(route, except: candidate.id, fouling: true, in: network)
        var standingAt: [StationID] = []
        for (place, other) in trains.enumerated() where other.id != candidate.id && other.position != nil {
            guard holding[place] || holder(of: route, except: candidate.id, waitedForBy: other, holders: holders) else { continue }
            if isLeading(other, onto: route, for: candidate, memo: &memo.paths) { continue }
            // Decision 1626: a final dwell also has waitingAtStop. Require
            // an onward call as in isLeading, or keep the follower at its
            // stop so dispatch can reroute it or move the idle train.
            guard advancingBehindStanding, isTrafficControlEnabled, blockSections,
                  case .waitingAtStop(let stop, let cycle)? = other.execution, other.movement.rate > 0,
                  other.call(after: stop, cycle: cycle) != nil else { return nil }
            let call = other.timetable[stop]
            guard !call.reverses, isStopped(other, at: call.station) else { return nil }
            let candidateWays = ways(of: candidate)
            if ways(of: other).contains(where: { candidateWays.contains($0.reversed) }) { return nil }
            standingAt.append(call.station)
        }
        // The longest distance whose track no other train holds.
        let blocked = blockedTrack(except: candidate.id, holders: holders)
        let envelopes = precomputed ?? authorityEnvelopes(of: candidate)
        let clear = clearOfBlocked(blocked, foulingEnds: foulingEndsTable(memo: &memo.paths))
        let free = longestAuthority(envelopes, from: 0, clearBase: clear.base(envelopes.base), clear: clear.stretch)
        let following = followingAuthority(envelopes, free: free)
        // A home signal can cut the last block short. Never start a
        // queue at an arbitrary point between boundaries.
        let authority = !standingAt.isEmpty && limit < following
            ? blockBoundary(envelopes, atOrBefore: limit) : min(following, limit)
        guard authority >= 1 else { return nil }
        // Decision 636: never left standing on track its line runs only
        // the other way.
        if !blockSections, standsAgainstTheLine(candidate, envelopes, authority: authority, memo: &memo) { return nil }
        // Decision 1170: nor, with block sections, out of a depot to stand
        // on its lead.
        if blockSections, standsOnDepotLead(candidate, envelopes, authority: authority, memo: &memo) { return nil }
        var train = candidate
        train.reservation = authorityEnvelope(envelopes, to: authority).sorted()
        if !standingAt.isEmpty {
            guard let held = self.authority(of: train, memo: &memo)?.left, held >= authority,
                  clearsStation(train, envelopes, at: authority, memo: &memo),
                  held == authority || clearsStation(train, envelopes, at: held, memo: &memo),
                  oneWayToBlock(candidate, envelopes, distance: authority, behind: standingAt, memo: &memo)
            else { return nil }
        }
        return train
    }

    /// Decision 1626: check the whole train at the boundary and at the
    /// last point its reserved spans allow. Rebuild the trail as moveTrains
    /// does: even a head on plain track can leave the tail over a turnout.
    private func clearsStation(_ train: Train, _ envelopes: AuthorityEnvelopes, at distance: Int64, memo: inout DirectionMemo) -> Bool {
        guard distance > train.length, case .onEdge(let start, _)? = train.position else { return false }
        let end = travelling(train, distance: distance, memo: &memo)
        guard case .onEdge(_, let offset) = end.position else { return false }
        var stopped = train
        stopped.position = end.position
        stopped.trailEdges = networkTrail(after: start.edge, trail: train.trailEdges,
                                          entered: train.movement.edges[train.movement.cursor..<end.cursor],
                                          offset: offset, length: train.length)
        let body = bodyStretches(of: stopped)
        guard !body.isEmpty, foulingNodes(covering: body).isEmpty else { return false }
        for stretch in body {
            let id = stretch.traversal.edge
            guard let edge = network.ends(ofEdge: id) else { return false }
            let (low, high) = stretch.traversal.direction == .forward
                ? (stretch.from, stretch.to) : (edge.length - stretch.to, edge.length - stretch.from)
            // A turnout's stem need not itself be a fouling end.
            if low < RailwayNetwork.junctionZone, (network.node(edge.from)?.ends.count ?? 0) > 2 { return false }
            if edge.length - high < RailwayNetwork.junctionZone, (network.node(edge.to)?.ends.count ?? 0) > 2 { return false }
            if network.platforms(on: id).contains(where: { $0.start <= high && low <= $0.end }) { return false }
        }
        let occupied = Set(resources(covering: body))
        guard occupied.isDisjoint(with: envelopes.base) else { return false }
        for case .span(let span) in occupied where network.foulingSpans[span]?.isEmpty == false { return false }
        return true
    }

    /// No opposing use anywhere on the way out, even on an edge already
    /// cleared by the tail. A timetable without a return working must not
    /// make single track look one-way: require a way back on separate track.
    private func oneWayToBlock(_ candidate: Train, _ envelopes: AuthorityEnvelopes, distance: Int64,
                               behind stations: [StationID], memo: inout DirectionMemo) -> Bool {
        guard let origin = stationsStoppedAt(by: candidate.id).first else { return false }
        let end = authorityEnd(envelopes, to: distance)
        var reverse: Set<TrackTraversal> = []
        for index in 0...end.index {
            let stretch = index == end.index ? end.part : envelopes.stretches[index]
            // A shared departure berth can lead straight to the split.
            // Never exempt track on which the train would wait.
            if index == 0, stretch.to - stretch.from <= Self.throatReach,
               envelopes.ends[index] < distance - candidate.length,
               transitions(after: stretch.traversal).count > 1,
               network.platforms(on: stretch.traversal.edge).contains(where: { $0.station == origin }) { continue }
            if stretch.to > stretch.from { reverse.insert(stretch.traversal.reversed) }
        }
        guard !reverse.isEmpty, !hasOpposingTraffic(reverse, for: candidate, memo: &memo) else { return false }
        return stations.allSatisfy { station in
            station != origin && berths(of: station, length: candidate.length).contains { berth in
                let start = TrainPosition.onEdge(berth.traversal, offset: berth.offset)
                return path(from: start, toStation: origin, length: candidate.length,
                            avoiding: Set<TrackResource>(), forbidden: reverse) != nil
            }
        }
    }

    /// Decision 636: whether `candidate`, its head stopped `authority`
    /// along its route short of its end, would stand on track its line
    /// runs only the other way (decision 527's
    /// ``oneWayAgainst(_:length:)``). Never when it stands on such track
    /// already. A train following another (Stage U2) could be left there,
    /// head on with the line's own trains, when the one ahead stops short:
    /// an empty run out of the Qingpu depot of the Taoyuan Airport MRT,
    /// whose track joins only the eastbound line, met an eastbound service
    /// at THSR Taoyuan, and neither moved again (TYMC-REBUILD-4). It may
    /// still stop short of such track, or reach its end there.
    func standsAgainstTheLine(_ candidate: Train, _ envelopes: AuthorityEnvelopes, authority: Int64, memo: inout DirectionMemo) -> Bool {
        guard authority < envelopes.length,
              let line = lines.first(where: { $0.hasRuns && $0.trains.contains(candidate.id) }) else { return false }
        let key = PathMemo.LineAgainst(line: line.id, length: candidate.length)
        let against: Set<TrackTraversal>
        if let known = memo.paths.against[key] { against = known } else {
            against = oneWayAgainst(line, length: candidate.length)
            memo.paths.against[key] = against
        }
        guard !against.isEmpty, !bodyStretches(of: candidate).contains(where: { against.contains($0.traversal) }) else { return false }
        // Its body, from `tail` to its head, along its route.
        let tail = authority - candidate.length
        var start: Int64 = 0
        for (stretch, end) in zip(envelopes.stretches, envelopes.ends) {
            defer { start = end }
            guard start < authority else { break }
            if end > tail, end > start, against.contains(stretch.traversal) { return true }
        }
        return false
    }

    /// Decision 1170: whether `candidate`, an empty train of a line with
    /// runs about to leave a siding of a depot following the trains ahead
    /// (Stage U2), would stand, its head `authority` along its route
    /// short of its end, on the depot's own track or foul it: the track
    /// of its way before the first edge its line's services run along
    /// (``plannedEdges(of:length:)``), the lead and the turnouts that join
    /// it to the line. With block sections only: without them a following
    /// train claims the rest of its route (decision 56, point 6).
    ///
    /// A depot's lead is one track both ways. On the Kagoshima tram's
    /// Route 2 under the realistic rules, the train out of the depot at
    /// 21:51 for the 22:00 run from Nakagori followed a service as far as
    /// the end of the lead and stood there; the next service ended its run
    /// at Shinden ahead of it, on its way, and was to go into the depot
    /// over the lead. Neither could move, nor the trains ending their runs
    /// behind them, until the first runs of the morning, which left 6 to
    /// 28 minutes late. As a depot's starting signal clears only with the
    /// way set onto the line, the train now stays on its siding until it
    /// can stand clear of the lead. Only on a line whose runs stop
    /// everywhere (decision 605; as decisions 1156 and 1157), whose depot
    /// has the lead as its only way out (``isOnlyWay(into:lead:from:)``):
    /// on the Taoyuan Airport MRT, with expresses, the train out of Luzhu
    /// at 07:03 for Shanbi was kept and Shanbi waited 22.7 minutes at
    /// 07:44 for a train due every 15. Decision 1207: and only when another
    /// train wants to enter the depot or is ending its service with no run
    /// to take (``depotHasIncoming(_:except:)``), as standing on the lead
    /// holds no running track and can deadlock only against an incoming
    /// depot run.
    func standsOnDepotLead(_ candidate: Train, _ envelopes: AuthorityEnvelopes, authority: Int64, memo: inout DirectionMemo) -> Bool {
        guard authority < envelopes.length, candidate.isDeadheading, let first = candidate.timetable.first,
              station(id: first.station)?.isDepot == true, case .onEdge(let traversal, _)? = candidate.position,
              network.platforms(on: traversal.edge).contains(where: { $0.station == first.station }),
              let line = lines.first(where: { $0.hasRuns && $0.trains.contains(candidate.id) }),
              !line.runs.contains(where: { !$0.passes.isEmpty })
        else { return false }
        let key = PathMemo.LineAgainst(line: line.id, length: candidate.length)
        let planned: Set<TrackEdgeID>
        if let known = memo.paths.planned[key] { planned = known } else {
            planned = plannedEdges(of: line, length: candidate.length)
            memo.paths.planned[key] = planned
        }
        guard let onto = envelopes.stretches.firstIndex(where: { planned.contains($0.traversal.edge) }), onto > 0 else { return false }
        let lead = bodyStretches(of: candidate) + envelopes.stretches[..<onto]
        let joins = envelopes.stretches[onto - 1].traversal.edge
        let single: Bool
        if let known = memo.paths.singleLead[joins] { single = known } else {
            let edges = Set(lead.map(\.traversal.edge)).filter { edge in !network.platforms(on: edge).contains { $0.station == first.station } }
            single = network.endNode(of: envelopes.stretches[onto - 1].traversal).map { isOnlyWay(into: first.station, lead: edges, from: $0) } ?? false
            memo.paths.singleLead[joins] = single
        }
        guard single, depotHasIncoming(first.station, except: candidate.id) else { return false }
        var standing = candidate
        standing.reservation = []
        let end = travelling(standing, distance: authority, memo: &memo)
        standing.position = end.position
        standing.movement.cursor = end.cursor
        return network.fouls(held(standing), Set(resources(covering: lead)).union(foulingNodes(covering: lead)))
    }

    /// Decision 1207: whether any other train wants to enter `depot` now
    /// (deadheading to it) or is on a line using `depot` and standing idle
    /// or ending its service at a stop with no run to take within
    /// ``runDepotLookahead`` (and so about to return to `depot`).
    ///
    /// A train leaving `depot` with partial authority that stops on `depot`'s
    /// single lead holds no running track and can deadlock only against a
    /// train that needs to enter `depot` over that lead. During a morning
    /// peak ramp-up when no train is returning to `depot`, holding pull-outs
    /// on their sidings delays every departure behind nearby mainline trains
    /// (Hong Kong SIL+TCL realistic: 32 → 59 late trips under decision 1170).
    func depotHasIncoming(_ depot: StationID, except id: TrainID) -> Bool {
        if trains.contains(where: { $0.id != id && $0.execution != nil && $0.isDeadheading && $0.timetable.last?.station == depot }) {
            return true
        }
        let now = clock.now.seconds
        for line in lines where line.hasRuns && line.depots.contains(depot) {
            var startsByStation: [StationID: [Int64]] = [:]
            func starts(at station: StationID) -> [Int64] {
                if let known = startsByStation[station] { return known }
                let computed = pendingRunStarts(of: line, from: station)
                startsByStation[station] = computed
                return computed
            }
            for otherID in line.trains where otherID != id {
                guard let other = train(id: otherID), other.placement != nil, other.movement.rate > 0 else { continue }
                if other.execution != nil, other.isDeadheading { continue }
                if other.execution == nil {
                    guard !isInDepot(other, of: line), let at = stationsStoppedAt(by: otherID).first,
                          station(id: at)?.isDepot == false
                    else { continue }
                    let horizon = now + Self.runDepotLookahead
                    if !starts(at: at).contains(where: { $0 <= horizon }) { return true }
                } else if let last = other.timetable.last, station(id: last.station)?.isDepot == false {
                    let late = max(Int64(0), lateness(of: otherID) ?? 0)
                    let arrival = last.arrival.seconds.addingReportingOverflow(late).overflow ? .max : last.arrival.seconds + late
                    let horizon = arrival.addingReportingOverflow(Self.runDepotLookahead).overflow ? .max : arrival + Self.runDepotLookahead
                    if !starts(at: last.station).contains(where: { $0 + LineRun.latestDispatch >= arrival && $0 <= horizon }) {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// Decision 1170: whether the edges `lead` are the depot `depot`'s
    /// only way to the line near `junction`, where they join it: no other
    /// track within 8 km of the junction, either way, leads to one of the
    /// depot's sidings. A depot with a lead in and a lead out (Taoyuan
    /// Airport MRT's Luzhu) has two; the Kagoshima tram's Kotsukyoku depot
    /// one, which trains in and out share.
    func isOnlyWay(into depot: StationID, lead: Set<TrackEdgeID>, from junction: TrackNodeID) -> Bool {
        let reach = 8_000 * Int64(WorldCoordinate.unitsPerMetre)
        var best: [TrackNodeID: Int64] = [junction: 0]
        var open: [(node: TrackNodeID, distance: Int64)] = [(junction, 0)]
        while let (node, distance) = open.popLast() {
            guard let ends = network.node(node)?.ends else { continue }
            for end in ends where !lead.contains(end.edge) {
                if network.platforms(on: end.edge).contains(where: { $0.station == depot }) { return false }
                guard let edge = network.ends(ofEdge: end.edge) else { continue }
                let next = edge.from == node ? edge.to : edge.from, far = distance + edge.length
                guard far <= reach, far < best[next] ?? .max else { continue }
                best[next] = far
                open.append((next, far))
            }
        }
        return true
    }

    /// Whether train `other`, following a train, waits for any of
    /// `route`, as ``holder(of:except:)`` asks of each train for train
    /// `id`; what it holds or fouls is asked of all the trains at once (see
    /// ``TrackHolders/holding(_:except:fouling:in:)``).
    func holder(of route: TrackCover, except id: TrainID, waitedForBy other: Train, holders: TrackHolders) -> Bool {
        guard let claim = holders.claims[other.id], holders.binds(claim, id) else { return false }
        return holders.waits(claim, forAnyIn: route)
            || claim.foulingWaiting.contains { network.foulingSpans[$0]!.contains { route.contains(.span($0)) } }
    }

    /// Whether `train` leads the way along `route`, the route envelope of
    /// `follower`, a train that would follow it (see
    /// ``followingAuthority(of:route:memo:)``). A train that runs along any edge
    /// of the follower's way the other way round comes towards it and is
    /// never followed.
    func isLeading(_ train: Train, onto route: TrackCover, for follower: Train, memo: inout PathMemo) -> Bool {
        isLeading(train, onto: route, followerWays: ways(of: follower), memo: &memo)
    }

    /// The traversals `follower` stands on and those of its route: what
    /// ``isLeading(_:onto:for:memo:)`` asks of a train that would follow.
    func ways(of follower: Train) -> Set<TrackTraversal> {
        Set((bodyStretches(of: follower) + routeStretches(of: follower).stretches).map(\.traversal))
    }

    /// ``isLeading(_:onto:for:memo:)`` with the follower's ``ways(of:)`` given,
    /// worked out only when they are asked.
    func isLeading(_ train: Train, onto route: TrackCover, followerWays: @autoclosure () -> Set<TrackTraversal>, memo: inout PathMemo) -> Bool {
        guard case .travellingToStop(let stop, let cycle)? = train.execution, train.movement.rate > 0,
              routeStretches(of: train).moves, blockSections || !isFollowing(train) || holdsToItsApproach(train, memo: &memo)
        else { return false }
        let ways = followerWays()
        for stretch in bodyStretches(of: train) + routeStretches(of: train).stretches where ways.contains(stretch.traversal.reversed) {
            return false
        }
        guard !stopsOn(route, train) else {
            return !train.timetable[stop].reverses && train.call(after: stop, cycle: cycle) != nil
        }
        return true
    }

    /// Whether `train`, travelling to a call, stops for it on track `route`
    /// covers (or, if `fouling`, fouls it there): for a train following
    /// another (decision 212), where it stops for its call, not where its
    /// authority ends.
    func stopsOn(_ route: TrackCover, _ train: Train, fouling: Bool = true) -> Bool {
        stopping(train, fouling: fouling).isOn(route)
    }

    /// Decision 1038: the track `train` stands on, and if `fouling` the
    /// junctions it fouls, where the route it travels ends (see
    /// ``arrived(_:)``): what ``stopsOn(_:_:fouling:)`` asks of every
    /// route, worked out once for a train asked about many.
    struct Stopping {
        let occupied: [TrackResource]
        let fouling: [TrackResource]

        /// ``GameWorld/stopsOn(_:_:fouling:)`` of `route`.
        func isOn(_ route: TrackCover) -> Bool {
            occupied.contains(where: route.contains) || fouling.contains(where: route.contains)
        }
    }

    func stopping(_ train: Train, along stretches: [TrackStretch]? = nil, fouling: Bool = true) -> Stopping {
        let arrived = arrived(train, along: stretches)
        return Stopping(occupied: occupied(arrived), fouling: fouling ? foulingNodes(covering: bodyStretches(of: arrived)) : [])
    }

    /// `train` where the route it travels ends, holding nothing.
    func arrived(_ train: Train, along stretches: [TrackStretch]? = nil) -> Train {
        var arrived = train
        arrived.reservation = []
        let distance: Int64
        if let stretches {
            var left: Int64 = 0
            for stretch in stretches {
                let (sum, overflow) = left.addingReportingOverflow(stretch.to - stretch.from)
                left = overflow ? .max : sum
            }
            distance = left
        } else {
            distance = routeLength(of: train)
        }
        let end = travelling(arrived, distance: distance)
        arrived.position = end.position
        arrived.movement.cursor = end.cursor
        return arrived
    }
}
