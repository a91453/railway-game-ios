// Tandem stabling (decision 1725, TANDEM-DEPOT-STABLING). Until now a
// siding of a depot held one train, whatever its length (decision 221:
// "a train running into a depot takes a free siding, not the one where the
// trains before it stand"), so a depot needed a siding a train, and the
// real yards, whose tracks each hold two sets or more one behind the other
// (縦列留置), could not be laid as they are.
//
// A siding long enough now holds several trains in a row:
//
// - Where they stand. A siding's platform has a slot for every
//   ``GameWorld/tandemGap`` and train length that fit in it
//   (``GameWorld/stablingSlots(platform:length:)``), counted from the far
//   end the way a train runs in: slot 0 is the one today's single berth
//   is, at the buffer stop of a dead-end siding, and the numbers rise
//   towards the points. A siding too short for two is as it was.
// - Running in. An empty siding first, as before. Only when every siding
//   has a train does one go in behind the trains standing on a siding, to
//   the slot next to them, and only behind trains it shares its line's
//   runs with (``GameWorld/stablesWith(_:_:)``): whichever of them its line
//   wants next, the one nearest the points can go.
// - Running out. A train with another between it and the points is boxed
//   in (``GameWorld/isBoxedIn(_:at:turned:)``) and is not sent out; the
//   next of its line in ID order that can leave is. Last in, first out.
//
// Nothing is saved: a slot is where a train's head stands on its siding,
// which a save already holds, and the slots, who is boxed in and what room
// a depot has are worked out from the network and the trains each time.

/// A place a train stands at on a siding of a depot (decision 1725): one
/// of the slots of ``GameWorld/depotStablingSlots(_:length:)``.
public struct DepotStablingSlot: Hashable, Sendable {
    /// The siding's edge.
    public let edge: TrackEdgeID
    /// The way along the edge a train runs in to stand there.
    public let direction: TrackEdgeDirection
    /// 0 at the far end the way a train runs in (the buffer stop of a
    /// dead-end siding), rising towards where it runs in from.
    public let number: Int
    /// From where to where along the edge, measured from its `from` node,
    /// the train stands: its last car's centre and its first's, or the
    /// other way round (see ``Train/length``). The cars themselves reach
    /// half a car further at each end, within ``GameWorld/tandemGap``.
    public let start: Int64
    public let end: Int64

    /// How far along its way in a train's head stands there: the offset
    /// of its position on the traversal `direction` of `edge`, `length`
    /// the edge's.
    func headOffset(onEdgeOfLength length: Int64) -> Int64 {
        direction == .forward ? end : length - start
    }
}

extension GameWorld {
    // MARK: - Slots

    /// How far apart two trains on one siding stand, from the centre of
    /// the last car of one to the centre of the first car of the other
    /// (decision 1725): 2,048 units, 32 m. The cars reach half a car
    /// beyond their centres, so a train of the longest cars (25 m) has
    /// 7 m clear of the next and one of 16 m cars 16 m; and it is more
    /// than a span of track (``RailwayNetwork/spanLength``, 16 m), so a
    /// boundary between two spans always lies between two trains and
    /// neither holds track the other stands on.
    public static let tandemGap: Int64 = 2_048

    /// How many trains `length` long (see ``Train/length``) stand one
    /// behind another on a siding whose platform is `platform` long
    /// (decision 1725): one when it fits, and one more for every
    /// ``tandemGap`` and length beyond that. 0 when it does not fit.
    public static func stablingSlots(platform: Int64, length: Int64) -> Int {
        guard length >= 0, platform >= length else { return 0 }
        return Int((platform - length) / (length + tandemGap)) + 1
    }

    /// The slots of depot `station` for a train `length` long (decision
    /// 1725): for each of its platforms the train fits, in order along
    /// the track, each way a train can run in, slot 0 first. Empty when
    /// `station` is no depot. Slots of the two ways along one platform
    /// overlap: a train standing in one takes the room of those it lies
    /// over, and how many trains a platform holds is the count one way
    /// (``depotStablingCapacity(_:length:)``).
    public func depotStablingSlots(_ station: StationID, length: Int64) -> [DepotStablingSlot] {
        guard self.station(id: station)?.isDepot == true, length >= 0 else { return [] }
        var slots: [DepotStablingSlot] = []
        for platform in network.platforms(of: station) {
            let count = Self.stablingSlots(platform: platform.length, length: length)
            let step = length + Self.tandemGap
            for direction in [TrackEdgeDirection.forward, .backward] {
                for number in 0..<count {
                    let (start, end) = direction == .forward
                        ? (platform.end - Int64(number) * step - length, platform.end - Int64(number) * step)
                        : (platform.start + Int64(number) * step, platform.start + Int64(number) * step + length)
                    slots.append(DepotStablingSlot(edge: platform.edge, direction: direction, number: number, start: start, end: end))
                }
            }
        }
        return slots
    }

    /// How many trains `length` long depot `station` holds, each siding
    /// filled one behind another (decision 1725,
    /// ``stablingSlots(platform:length:)``); 0 when `station` is no depot.
    /// What a depot of a line needs is this at least as many as the line's
    /// trains that end the night there, each siding's trains of one line.
    public func depotStablingCapacity(_ station: StationID, length: Int64) -> Int {
        guard self.station(id: station)?.isDepot == true else { return 0 }
        return network.platforms(of: station).reduce(0) { $0 + Self.stablingSlots(platform: $1.length, length: length) }
    }

    /// Decision 1725: the berths of station `id` beyond those of
    /// ``berths(of:length:)``, for a train `length` long: on each siding
    /// of a depot long enough for two such trains one behind the other,
    /// each way in, slot 1 and on (``stablingSlots(platform:length:)``),
    /// each a train's length and ``tandemGap`` short of the one before.
    /// Empty at a station that is no depot. A way there ends at one only
    /// when it is asked for by name (`eligible`), so every other search
    /// finds the berths it did.
    func tandemBerths(of id: StationID, length: Int64) -> [Berth] {
        let step = length + Self.tandemGap
        var depot: Bool?
        var berths: [Berth] = []
        for platform in network.platforms(of: id) where platform.length - length >= step {
            if depot == nil { depot = station(id: id)?.isDepot == true }
            guard depot == true, let edge = network.edge(platform.edge) else { break }
            let forward = TrackTraversal(edge: platform.edge, direction: .forward), backward = TrackTraversal(edge: platform.edge, direction: .backward)
            for slot in 1..<Int64(Self.stablingSlots(platform: platform.length, length: length)) {
                berths.append(Berth(traversal: forward, offset: platform.end - slot * step))
                berths.append(Berth(traversal: backward, offset: edge.length - platform.start - slot * step))
            }
        }
        return berths
    }

    /// Decision 1725: whether depot `station` has a siding that holds two
    /// trains `length` long, one behind the other. Without one it is run
    /// as before in every way.
    func hasTandemSidings(_ station: StationID, length: Int64) -> Bool {
        network.platforms(of: station).contains { $0.length - length >= length + Self.tandemGap }
    }

    // MARK: - Who stands where

    /// The part of `edge` the body of `train` lies along now, from its
    /// last car's centre to its first's, measured from the edge's `from`
    /// node; `nil` when none of it is on the edge.
    func standingRange(of train: Train, on edge: TrackEdgeID) -> ClosedRange<Int64>? {
        guard case .onEdge(let traversal, _)? = train.position, traversal.edge == edge || train.trailEdges.contains(edge),
              let length = network.edge(edge)?.length
        else { return nil }
        var range: ClosedRange<Int64>?
        for stretch in bodyStretches(of: train) where stretch.traversal.edge == edge {
            let (low, high) = stretch.traversal.direction == .forward ? (stretch.from, stretch.to) : (length - stretch.to, length - stretch.from)
            range = range.map { min($0.lowerBound, low)...max($0.upperBound, high) } ?? low...high
        }
        return range
    }

    /// The part of `edge` the body of `train`, on its way, will lie along
    /// once its path is spent, when its path ends on `edge` (see
    /// ``standingRange(of:on:)``); `nil` when it ends elsewhere. The whole
    /// edge when the way it comes along it cannot be told.
    func endingRange(of train: Train, on edge: TrackEdgeID) -> ClosedRange<Int64>? {
        guard case .onEdge(let traversal, _)? = train.position, let length = network.edge(edge)?.length else { return nil }
        let last: TrackTraversal
        if train.movement.remainingEdges.isEmpty {
            guard traversal.edge == edge else { return nil }
            last = traversal
        } else {
            guard train.movement.edges.last == edge else { return nil }
            guard let entered = pathAhead(of: train).last, entered.edge == edge else { return 0...length }
            last = entered
        }
        let head = train.movement.end ?? length
        let tail = max(0, head - train.length)
        return last.direction == .forward ? tail...head : (length - head)...(length - tail)
    }

    /// Decision 1725: what stands on a siding of a depot and what is
    /// bound for it, as ``depotUse(_:besides:)`` finds it.
    struct SidingUse {
        /// The trains without a service with any of their body on it,
        /// each with the part of it they lie along.
        var standing: [(train: TrainID, range: ClosedRange<Int64>)] = []
        /// Whether a train with a service is on it (running in, or sent
        /// out and not yet gone) or runs to end its timetable on it.
        var busy = false
    }

    /// Decision 1725: the use of each siding of depot `station` by the
    /// trains other than `id` (by its edge; none for a siding nothing is
    /// on or bound for), and how many trains on their way to end their
    /// timetable there have no siding yet: their way does not end on one
    /// and they are on none (sent in and still to set off, or kept from
    /// their siding).
    func depotUse(_ station: StationID, besides id: TrainID) -> (sidings: [TrackEdgeID: SidingUse], unrouted: Int) {
        let edges = Set(network.platforms(of: station).map(\.edge))
        var sidings: [TrackEdgeID: SidingUse] = [:]
        var unrouted = 0
        for other in trains where other.id != id {
            guard case .onEdge? = other.position else { continue }
            var touches = false
            if bodyMayTouch(edges, of: other) {
                for edge in edges {
                    guard let range = standingRange(of: other, on: edge) else { continue }
                    touches = true
                    if other.execution == nil {
                        sidings[edge, default: SidingUse()].standing.append((other.id, range))
                    } else {
                        sidings[edge, default: SidingUse()].busy = true
                    }
                }
            }
            guard other.execution != nil, other.timetable.last?.station == station else { continue }
            if let last = other.movement.edges.last, edges.contains(last) {
                sidings[last, default: SidingUse()].busy = true
            } else if !touches {
                unrouted += 1
            }
        }
        return (sidings, unrouted)
    }

    /// Decision 1725: whether trains `a` and `b` are sent out for the same
    /// runs: both of one line, and on a line without runs both of one of
    /// its streams (a pattern's trains, or one way round a ring). Only
    /// such trains stand one behind another on a siding: whichever its
    /// line wants next, the one nearest the points serves, so the one
    /// behind is never wanted while it is boxed in. A train of another
    /// line, or of none, behind which one stood would wait for that
    /// line's next run for its own.
    func stablesWith(_ a: TrainID, _ b: TrainID) -> Bool {
        guard let id = assignedLine(of: a), assignedLine(of: b) == id, let line = line(id: id) else { return false }
        return line.hasRuns || line.dispatchStream(of: a) == line.dispatchStream(of: b)
    }

    // MARK: - Running in

    /// Decision 1725: the berths of depot `station`, one with a siding
    /// for two (``hasTandemSidings(_:length:)``), that `train` may run to
    /// now.
    ///
    /// - `empty`: slot 0, either way in, of each siding the train fits
    ///   that no train is on or bound for: the berths it took before.
    /// - `behind`: on each siding where only trains without a service
    ///   stand, each sent out for the same runs as `train`
    ///   (``stablesWith(_:_:)``), and none is bound for, the slot next to
    ///   them each way in: the first whose train stands ``tandemGap``
    ///   clear of every one of them, all of them beyond it. None where a
    ///   train with a service is on the siding or bound for it: one sent
    ///   out and not yet gone would be boxed in, and of two on their way
    ///   to one siding the one bound for the far slot may come second.
    ///
    /// `left` is how many more sidings have such a berth than trains
    /// bound for the depot have no siding yet (``depotUse(_:besides:)``):
    /// a siding takes one train on its way at a time.
    func tandemBerths(_ station: StationID, for train: Train) -> (empty: [Berth], behind: [Berth], left: Int) {
        let use = depotUse(station, besides: train.id)
        let step = train.length + Self.tandemGap
        var empty: [Berth] = [], behind: [Berth] = []
        var sidings: Set<TrackEdgeID> = []
        for platform in network.platforms(of: station) where platform.length >= train.length {
            guard let edge = network.edge(platform.edge) else { continue }
            let siding = use.sidings[platform.edge]
            if siding?.busy == true { continue }
            let standing = siding?.standing ?? []
            let forward = TrackTraversal(edge: platform.edge, direction: .forward), backward = TrackTraversal(edge: platform.edge, direction: .backward)
            if standing.isEmpty {
                empty.append(Berth(traversal: forward, offset: platform.end))
                empty.append(Berth(traversal: backward, offset: edge.length - platform.start))
                sidings.insert(platform.edge)
                continue
            }
            let slots = Self.stablingSlots(platform: platform.length, length: train.length)
            guard slots > 1, standing.allSatisfy({ stablesWith(train.id, $0.train) }) else { continue }
            func slot(clearing distance: Int64) -> Int64 {
                distance <= 0 ? 0 : (distance + step - 1) / step
            }
            // Running in forward, every train beyond its head; backward,
            // every train before it.
            let nearest = standing.map(\.range.lowerBound).min()!, farthest = standing.map(\.range.upperBound).max()!
            let ahead = slot(clearing: platform.end - (nearest - Self.tandemGap))
            if ahead < Int64(slots) {
                behind.append(Berth(traversal: forward, offset: platform.end - ahead * step))
                sidings.insert(platform.edge)
            }
            let back = slot(clearing: farthest + Self.tandemGap - platform.start)
            if back < Int64(slots) {
                behind.append(Berth(traversal: backward, offset: edge.length - (platform.start + back * step)))
                sidings.insert(platform.edge)
            }
        }
        return (empty, behind, sidings.count - use.unrouted)
    }

    // MARK: - Running out

    /// Decision 1725: whether `train`, standing without a service on a
    /// siding of `depot`, cannot leave it the way it would set off, as it
    /// stands or `turned` round: on its siding, between it and that end,
    /// another train stands clear of it, or one on its way will (its path
    /// ends there, see ``endingRange(of:on:)``). Such a train is not sent
    /// out: under traffic control it would wait for a route it cannot
    /// have, and without it run through the train in its way.
    ///
    /// Only a train clear of it boxes it in: trains run into a full
    /// depot's nearest siding without traffic control stand one on
    /// another, as before, and leave as before. `false` on a siding with
    /// no room for a second train beside this one.
    func isBoxedIn(_ train: Train, at depot: StationID, turned: Bool) -> Bool {
        guard case .onEdge(let traversal, let offset)? = train.position, let length = network.edge(traversal.edge)?.length else { return false }
        let chainage = traversal.direction == .forward ? offset : length - offset
        guard network.platforms(on: traversal.edge).contains(where: {
            $0.station == depot && $0.start <= chainage && chainage <= $0.end && $0.length - train.length >= Self.tandemGap
        }), let own = standingRange(of: train, on: traversal.edge) else { return false }
        // Turned round with its tail on another edge, nothing of this
        // siding lies ahead of it.
        if turned, offset < train.length { return false }
        let leavesForward = (traversal.direction == .forward) != turned
        let edges: Set<TrackEdgeID> = [traversal.edge]
        for other in trains where other.id != train.id {
            let range: ClosedRange<Int64>?
            if other.execution != nil, let ending = endingRange(of: other, on: traversal.edge) {
                range = ending
            } else if bodyMayTouch(edges, of: other) {
                range = standingRange(of: other, on: traversal.edge)
            } else {
                range = nil
            }
            guard let range else { continue }
            if leavesForward ? range.lowerBound > own.upperBound : range.upperBound < own.lowerBound { return true }
        }
        return false
    }
}
