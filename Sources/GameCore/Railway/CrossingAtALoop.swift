// Crossing at a loop (decision 1674). With traffic control and block
// sections on, a service of a line with runs setting off on a long leg
// (decision 294) must find its way free as far as its approach (decision
// 1125), and waits for a train coming at it over single track (decision
// 1363). On a single line with expresses that is most of the day: the
// South-Link Line's trains out of Fangliao that call nowhere before Dawu,
// Zhiben or Taitung need 26 to 67 km of single track with no train on it,
// and the first run of the morning that did not find it was dropped half an
// hour later, its train left at the wrong end of the line for the rest of
// the day. A real single line crosses its trains at the loops between.
//
// So such a service that cannot take its leg sets off for a loop on its
// way instead: the farthest stop of its line before its call, with a track
// to stand on and another to pass by, that it can take the whole way to
// now and where it stands in no train's way. There it is at a passing
// place (Stage V2, decision 58): it goes on to its call when its way is
// free, or to the next loop the same way. A train a due run would send out
// that way is put on its run where it stands, as a ready train is, so the
// run is late rather than dropped. And such a service no longer follows a
// train onto single track part of the way (Stage U2): stopped at the end
// of what it had taken, between loops, it faced the train due on the track
// ahead of it, and neither could move.
//
// Empty runs do not cross so: sent to loops on their way into a depot, the
// Pingtung Line's day did not end.
//
// Nothing is saved: a passing place is where the train stands with its
// path spent, as decision 58 has it. Without block sections nothing
// changes: there a train put on its run and held stands in the way of the
// trains decision 609 sends in, and the Pingtung Line's day ended in a
// deadlock of fifteen trains.

extension GameWorld {
    /// Decision 1674: how much of its way a service must share with trains
    /// planned the other way to be on single track: more than
    /// ``approachHold``, 4 km, as a terminus's throat and the crossovers
    /// before it are shorter.
    static let crossingSharedTrack: Int64 = approachHold

    /// Decision 1674: whether more than ``crossingSharedTrack`` of
    /// `stretches`, of `candidate`'s way, is track another train's service
    /// or a line's plan runs the other way (see
    /// ``opposingParts(for:memo:)``): single track.
    func runsOnSingleTrack(_ candidate: Train, along stretches: [TrackStretch], memo: inout DirectionMemo) -> Bool {
        let parts = opposingParts(for: candidate, memo: &memo)
        var shared: Int64 = 0
        for stretch in stretches where stretch.to > stretch.from {
            let reverse = stretch.traversal.reversed
            guard parts.directions.contains(where: { $0.contains(reverse) }) else { continue }
            shared += stretch.to - stretch.from
            if shared > Self.crossingSharedTrack { return true }
        }
        return false
    }

    /// Decision 1674: the way for `candidate`, a service of `line` about to
    /// set off from `here` for its call on a leg longer than
    /// ``approachReach`` over single track (see
    /// ``runsOnSingleTrack(_:along:memo:)``), to a loop where it crosses the
    /// trains coming at it, and the whole way's length through it to the
    /// call; `nil` if there is none. Of the line's stops between `here` and
    /// the call, the farthest with platforms on two tracks or more and a
    /// berth that the train can take the way to now (whole, see
    /// ``reserving(_:following:memo:)``), that borrows no track against
    /// another train's planned direction on the way there or on from there
    /// (decision 57), keeps the whole way within ``detourAllowance`` of the
    /// leg, and where, standing, it is on the route of no train on its
    /// way; of that stop's berths, the shortest whole way.
    func crossingPlace(for candidate: Train, standingAt here: StationID, on line: ServiceLine, memo: inout DirectionMemo) -> (path: TrainPath, distance: Int64)? {
        guard case .travellingToStop(let stop, _)? = candidate.execution, let start = candidate.placement else { return nil }
        let call = candidate.timetable[stop].station
        guard let from = line.stops.firstIndex(of: here), let to = line.stops.firstIndex(of: call), abs(to - from) > 1 else { return nil }
        let route = routeStretches(of: candidate)
        guard route.moves else { return nil }
        let length = route.stretches.reduce(Int64(0)) { $0 + ($1.to - $1.from) }
        guard length > Self.approachReach, runsOnSingleTrack(candidate, along: route.stretches, memo: &memo) else { return nil }
        let onTheirWay = trains.filter { other in
            guard other.id != candidate.id, other.position != nil, case .travellingToStop? = other.execution else { return false }
            return true
        }
        let blocked = blockedTrack(except: candidate.id, holders: trackHolders(memo: &memo))
        let forbidden = opposingServiceTraversals(for: candidate, memo: &memo)
        let step = to > from ? -1 : 1
        var place = to + step
        while place != from {
            defer { place += step }
            let station = line.stops[place]
            guard self.station(id: station)?.isDepot == false else { continue }
            // A loop: a track to stand on and another to pass by.
            let berths = berths(of: station, length: candidate.length)
            guard Set(berths.map(\.traversal.edge)).count >= 2 else { continue }
            var best: (path: TrainPath, distance: Int64)?
            for berth in berths {
                guard let way = path(from: start.position, toStation: station, length: candidate.length, avoiding: blocked, forbidden: forbidden, only: berth),
                      way.distance > 0
                else { continue }
                let there = placement(start, after: way)
                // On from there as it faces: a crossing never turns round.
                guard let next = passingContinuation(from: there, to: call), next.start == there,
                      next.path.traversals.allSatisfy({ !forbidden.contains($0) })
                else { continue }
                let (distance, long) = way.distance.addingReportingOverflow(next.path.distance)
                guard !long, distance <= length + Self.detourAllowance, distance < best?.distance ?? .max else { continue }
                var routed = candidate
                follow(way, &routed)
                guard case .granted = reserving(routed, memo: &memo) else { continue }
                var standing = candidate
                standing.position = there.position
                standing.trailEdges = there.trailEdges
                standing.movement.edges = []
                standing.movement.cursor = 0
                standing.movement.end = way.end
                standing.reservation = []
                let stands = occupied(standing)
                guard !onTheirWay.contains(where: { other in
                    let cover = envelopeCover(of: other, memo: &memo)
                    return stands.contains(where: cover.contains)
                }) else { continue }
                best = (way, distance)
            }
            if let best { return best }
        }
        return nil
    }

    /// Decision 1674: the dispatcher's phase, once a minute, with traffic
    /// control and block sections on, after the ways out of a deadlock
    /// (``resolveDeadlock(memo:)``). Of the trains of lines with runs, in
    /// the order they are kept, the first that stands at a stop of its
    /// line, cannot take its route (``takingDeparture(_:memo:)``) and has a
    /// loop to cross at (``crossingPlace(for:standingAt:on:memo:)``):
    ///
    /// - a service due to leave, or stopped at a passing place, sets off
    ///   for the loop, taking the way there whole, as fast as it can, as
    ///   ``serviceSettingOffForAPassingPlace(in:memo:)`` sends one; leaving
    ///   a stop so is a departure like any other, counted over the whole
    ///   way to its call;
    /// - a train without a service that a due run would send out is put on
    ///   that run where it stands, as ``runTrainPutOnItsRun(in:memo:)``
    ///   puts one: once due to leave, it is the service above.
    ///
    /// One train at most each minute. Returns its ID, or `nil`.
    mutating func settingOffToCross(memo: inout DispatchMemo) -> TrainID? {
        guard isTrafficControlEnabled, blockSections else { return nil }
        for index in trains.indices {
            let train = trains[index]
            guard train.position != nil, train.movement.rate > 0, !train.isDeadheading,
                  let lineIndex = assignedLineIndex(of: train.id, known: &memo.directions.paths.trainLines), lines[lineIndex].hasRuns,
                  let here = stationsStoppedAt(by: train.id).first
            else { continue }
            let line = lines[lineIndex]
            if train.execution == nil {
                guard let due = dueRun(of: train, on: line, memo: &memo.directions),
                      let candidate = sentOut(train, on: due.timetable, paths: &memo.directions.paths)
                else { continue }
                guard case .held = takingDeparture(candidate, memo: &memo.directions),
                      crossingPlace(for: candidate, standingAt: here, on: line, memo: &memo.directions) != nil
                else { continue }
                trains[index].trafficVisits = []
                trains[index].timetable = due.timetable
                trains[index].timetablePeriod = nil
                trains[index].execution = .waitingAtStop(0)
                trains[index].isStandingAside = false
                trains[index].times = ServiceTimes(arrival: clock.now)
                logArrival(of: index)
                lines[lineIndex].runDays[due.run] = due.day
                return train.id
            }
            guard let candidate = departureRequest(of: train, memo: &memo.directions),
                  case .held = takingDeparture(candidate, memo: &memo.directions),
                  let crossing = crossingPlace(for: candidate, standingAt: here, on: line, memo: &memo.directions)
            else { continue }
            var aside = candidate
            follow(crossing.path, &aside)
            let fastest = run(of: aside, length: crossing.path.distance)
            aside.times?.run = fastest
            guard case .granted(let granted) = reserving(aside, memo: &memo.directions) else { continue }
            let left: Int? = if case .waitingAtStop(let stop, _)? = train.execution { stop } else { nil }
            setOff(index, as: granted)
            if let left {
                serve(departureOf: train.id, from: left, distance: crossing.distance)
            }
            return train.id
        }
        return nil
    }
}
