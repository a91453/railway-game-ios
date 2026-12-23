// Following to another berth (decision 1911). A train that ends its service
// at a station, or turns round there, is one no other may follow onto the
// berth it takes (``GameWorld/isLeading(_:onto:for:memo:)``). Every train
// sets off for the nearest berth, so two trains of a line bound for the same
// terminal were bound for the same track, and the second waited at the stop
// before until the first had come all the way in, with the terminal's other
// tracks empty all the while. On the North-Link and South-Link Lines that is
// a leg of 70 to 100 km. The ways round the dispatcher knew (decisions 57,
// 212 and 571) all ask for a way no train holds, and the way behind the
// first train is held from end to end.
//
// So such a train follows the first as far as the station and there goes to
// another berth, one no train stands at or is bound for.
//
// Nothing is saved: the berth is the end of the train's path, as ever.

extension GameWorld {
    /// Decision 1911: `candidate`, a service of a line with runs setting
    /// off for stop `stop` (of cycle `cycle`), kept from its way by a train
    /// ahead that stops on the berth it would take
    /// (``trainsBound(for:besides:)``), on a way to another berth of the
    /// station instead, following the trains ahead; or `nil`.
    ///
    /// The nearest berth it can take, no more than ``detourAllowance``
    /// farther than its own, clear of every train standing and of where
    /// every train on its way there will stand, borrowing no track against
    /// another train's planned direction (decision 57), from where it can go
    /// on to its next call (``goesOn(_:along:stop:paths:)``). Only on a leg
    /// longer than ``approachReach``, and without block sections on any leg
    /// of a line dispatched as a long one (``dispatchTier(of:memo:)``): a
    /// shorter leg is soon free, and the trains sent round so met the next
    /// departures in the station's throat. On the Yilan Line, with block
    /// sections, the peak gap was 14 minutes longer; without, the Airport
    /// MRT dropped two more runs and the Lok Ma Chau branch had eight more
    /// late. Never over single track (``singleTrackAhead(_:memo:)``),
    /// where the trains ahead are to come back the same way: on the
    /// Pingtung Line under the simple rules the runs late out of a depot
    /// went from 13 to 17 with it. Nor on a high-speed line
    /// (``isOnAHighSpeedLine(_:)``).
    func followingToAnotherBerth(_ candidate: Train, stop: Int, cycle: Int64, memo: inout DirectionMemo) -> Train? {
        guard isTrafficControlEnabled, let position = candidate.position, candidate.timetable.indices.contains(stop),
              let line = assignedLine(of: candidate.id, memo: &memo), line.hasRuns, !line.isHighSpeed
        else { return nil }
        let own = routeLength(of: candidate)
        guard own > Self.approachReach || !blockSections && dispatchTier(of: line, memo: &memo.paths) == .long else { return nil }
        let station = candidate.timetable[stop].station
        let bound = trainsBound(for: station, besides: candidate.id)
        guard !bound.isEmpty else { return nil }
        let route = envelopeCover(of: candidate, memo: &memo)
        guard bound.contains(where: { $0.isOn(route) }) else { return nil }
        let still = Set(trains.filter { train in
            guard case .travellingToStop? = train.execution, train.movement.rate > 0 else { return true }
            return false
        }.map(\.id))
        let taken = bound.reduce(into: blockedTrack(except: candidate.id, among: still, holders: trackHolders(memo: &memo)).resources) {
            $0.formUnion($1.occupied)
        }
        let (limit, long) = own.addingReportingOverflow(Self.detourAllowance)
        let forbidden = opposingServiceTraversals(for: candidate, memo: &memo)
        var ways: [TrainPath] = []
        for berth in berths(of: station, length: candidate.length) {
            guard let way = path(from: position, toStation: station, length: candidate.length, avoiding: taken, forbidden: forbidden, only: berth),
                  way.distance > 0, long || way.distance <= limit, goesOn(candidate, along: way, stop: stop, paths: &memo.paths)
            else { continue }
            ways.append(way)
        }
        for way in ways.sorted(by: { $0.distance < $1.distance }) {
            let other = rerouted(candidate, along: way, stop: stop, cycle: cycle)
            if !singleTrackAhead(authorityEnvelopes(of: other), memo: &memo.paths),
               case .granted(let granted) = reserving(other, following: true, memo: &memo) { return granted }
        }
        return nil
    }

    /// Decision 1911: whether a train ahead of `candidate`, a service of a
    /// line with runs setting off for `station` along `route`, stops on
    /// that way there: what makes ``followingToAnotherBerth(_:stop:cycle:memo:)``
    /// look for another berth. Its answer changes as the trains go on, so a
    /// departure kept so is asked again each time (see
    /// ``keepHeld(_:to:memo:)``).
    func isKeptByATrainBound(for station: StationID, _ candidate: Train, along route: TrackCover) -> Bool {
        followsRealTimetable(candidate) && !isOnAHighSpeedLine(candidate) && trainsBound(for: station, besides: candidate.id).contains { $0.isOn(route) }
    }

    /// Decision 1911: whether `train` is one of a high-speed line's, which
    /// the rules of that decision for double track leave as they were. At
    /// full speed a high-speed train is through 28 km in some six minutes,
    /// no time for the terminal ahead to clear: with them the Taiwan High
    /// Speed Rail had a third run late out of a depot, and the Tokaido
    /// Shinkansen two more deadlocked minutes at Kyoto.
    func isOnAHighSpeedLine(_ train: Train) -> Bool {
        lines.contains { $0.isHighSpeed && $0.trains.contains(train.id) }
    }

    /// Where the trains on their way to a call at `station`, but for
    /// `candidate`, will stand there.
    private func trainsBound(for station: StationID, besides candidate: TrainID) -> [Stopping] {
        trains.compactMap { other in
            guard other.id != candidate, other.position != nil, case .travellingToStop(let call, _)? = other.execution,
                  other.timetable[call].station == station
            else { return nil }
            return stopping(other)
        }
    }
}
