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
// Only on a single line (more than half of the track its plans run along
// single track, the only way between its ends): on the Pingtung Line,
// double but for 18 km past
// Chaozhou, trains for Fangliao went from loop to loop through Kaohsiung,
// 21 stations one after another, and the night's empty trains, now all
// sent, found the two sets kept at Pingtung for the morning on both tracks
// towards Kaohsiung.
//
// Of the empty runs only one into a depot crosses so: sent to loops on
// their way, the others made the Pingtung Line's day never end. A train
// its line would send into a depot sets off empty for a loop when it
// stands in the way of a deadlock, or at an end of the line with a train
// on every track: Taitung's four tracks hold the five and six trains the
// timetable stands there around noon only if those with no run to take
// leave for Fangliao's sidings, 98 km of single line away.
//
// Nothing is saved: a passing place is where the train stands with its
// path spent, as decision 58 has it.
//
// Decision 1911: without block sections as well. Decision 1674 left them out
// because the Pingtung Line's day ended in a deadlock of fifteen trains with
// it; that was before only single lines crossed so, and the Pingtung Line is
// none. The South-Link Line's trains out of its depot waited for the whole
// line to be free without it, and four of a day's left late.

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
            guard shared > Self.crossingSharedTrack else { continue }
            guard let line = assignedLine(of: candidate.id, memo: &memo) else { return false }
            return isSingleLine(line, length: candidate.length, memo: &memo.paths)
        }
        return false
    }

    /// Decision 1674: whether `line` is a single line, for a train of
    /// `length`: more than half of the track its plans run along
    /// (``plannedEdges(of:length:)``), by length, is single track
    /// (``singleTrack(memo:)``). A double line with a stretch of single
    /// track at one end is none: its trains wait at the end of the double
    /// track for the single stretch, as they did, and are not sent from
    /// loop to loop along the whole line.
    ///
    /// By the track and not by which way the plans run along it: a line of
    /// two stations turns its trains round at both, and its plans run both
    /// ways along one track of a double line (the Sanyo Shinkansen's 33 km
    /// between Shin-Kobe and Shin-Osaka, where trains held to cross at
    /// loops that are not there left 27 runs of a day unsent).
    func isSingleLine(_ line: ServiceLine, length: Int64, memo: inout PathMemo) -> Bool {
        let key = PathMemo.LineAgainst(line: line.id, length: length)
        if let known = memo.singleLines[key] { return known }
        let single = singleTrack(memo: &memo)
        var alone: Int64 = 0
        var all: Int64 = 0
        for edge in plannedEdges(of: line, length: length) {
            let track = network.edge(edge)?.length ?? 0
            all += track
            if single.contains(edge) { alone += track }
        }
        let answer = alone > all - alone
        memo.singleLines[key] = answer
        return answer
    }

    /// Decision 1674: the network's single track: the edges that are the
    /// only way between the track on either side of them. Two tracks side
    /// by side joined at both ends (a double line between its crossovers,
    /// a loop at a station) are each a way round the other and neither is
    /// single; the track between two loops is, and a track that ends at a
    /// buffer. The bridges of the graph of the network's edges and nodes,
    /// found in one walk (Tarjan), whatever order the edges are met in;
    /// kept in `memo`.
    func singleTrack(memo: inout PathMemo) -> Set<TrackEdgeID> {
        if let known = memo.singleTrack { return known }
        var ways: [TrackNodeID: [(edge: TrackEdgeID, to: TrackNodeID)]] = [:]
        for edge in network.edges {
            ways[edge.from, default: []].append((edge.id, edge.to))
            ways[edge.to, default: []].append((edge.id, edge.from))
        }
        var met: [TrackNodeID: Int] = [:]
        var lowest: [TrackNodeID: Int] = [:]
        var single: Set<TrackEdgeID> = []
        var count = 0
        for start in ways.keys where met[start] == nil {
            // The walk's stack: a node, the edge it was reached by, and
            // how many of its ways have been tried.
            var stack: [(node: TrackNodeID, by: TrackEdgeID?, tried: Int)] = [(start, nil, 0)]
            met[start] = count
            lowest[start] = count
            count += 1
            while let top = stack.last {
                let from = ways[top.node] ?? []
                if top.tried < from.count {
                    stack[stack.count - 1].tried += 1
                    let way = from[top.tried]
                    guard way.edge != top.by else { continue }
                    if let seen = met[way.to] {
                        lowest[top.node] = min(lowest[top.node] ?? seen, seen)
                    } else {
                        met[way.to] = count
                        lowest[way.to] = count
                        count += 1
                        stack.append((way.to, way.edge, 0))
                    }
                } else {
                    stack.removeLast()
                    guard let parent = stack.last, let by = top.by else { continue }
                    let low = lowest[top.node] ?? 0
                    lowest[parent.node] = min(lowest[parent.node] ?? low, low)
                    if low > (met[parent.node] ?? 0) { single.insert(by) }
                }
            }
        }
        memo.singleTrack = single
        return single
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
        guard let from = line.stops.firstIndex(of: here) else { return nil }
        // An empty run into a depot calls nowhere on the line: its way
        // runs past the stops whose platforms it goes through.
        guard let to = line.stops.firstIndex(of: call) ?? stopPast(from, along: candidate.movement.edges, on: line),
              abs(to - from) > 1
        else { return nil }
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
    /// control on (decision 1911: with block sections or without), after the ways out of a deadlock
    /// (``resolveDeadlock(memo:)``). Of the trains of lines with runs, in
    /// the order they are kept, the first that stands at a stop of its
    /// line, cannot take its route (``takingDeparture(_:memo:)``) and has a
    /// loop to cross at (``crossingPlace(for:standingAt:on:memo:)``):
    ///
    /// - a service due to leave, or stopped at a passing place, sets off
    ///   for the loop, taking the way there whole, as fast as it can, as
    ///   ``serviceSettingOffForAPassingPlace(in:memo:)`` sends one; leaving
    ///   a stop so is a departure like any other, counted over the whole
    ///   way to its call. So too an empty run on its way into a depot, but
    ///   no other empty run;
    /// - a train without a service that a due run would send out is put on
    ///   that run where it stands, as ``runTrainPutOnItsRun(in:memo:)``
    ///   puts one: once due to leave, it is the service above.
    ///
    /// One train at most each minute. Returns its ID, or `nil`.
    mutating func settingOffToCross(memo: inout DispatchMemo) -> TrainID? {
        guard isTrafficControlEnabled else { return nil }
        for index in trains.indices {
            let train = trains[index]
            guard train.position != nil, train.movement.rate > 0, crossesAtLoops(train),
                  let lineIndex = assignedLineIndex(of: train.id, known: &memo.directions.paths.trainLines), lines[lineIndex].hasRuns,
                  let here = stationsStoppedAt(by: train.id).first
            else { continue }
            let line = lines[lineIndex]
            if train.execution == nil {
                guard let due = dueRun(of: train, on: line, memo: &memo.directions),
                      let candidate = sentOut(train, on: due.timetable, paths: &memo.directions.paths)
                else {
                    // A train with no run to take, at an end of its line
                    // with a train on every track.
                    if everyTrackIsTaken(at: here, of: line), aTrainComesInBeforeOneLeaves(here, of: line, memo: &memo),
                       emptyRunSettingOffForALoop(index, of: line, from: here, memo: &memo) { return train.id }
                    continue
                }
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

    /// Decision 1674: whether `train` is one ``settingOffToCross(memo:)``
    /// sends to a loop: a service, or an empty run into a depot, and no
    /// other empty run.
    func crossesAtLoops(_ train: Train) -> Bool {
        !train.isDeadheading || (train.execution != nil && train.timetable.last.map { station(id: $0.station)?.isDepot == true } == true)
    }

    /// Decision 1674: `trains[index]`, without a service at the stop `here`
    /// of `line`, set off empty for a loop on its way into a depot; `false`
    /// if it is not. A train its line would send into a depot now
    /// (``runDepotEntryCandidates(of:memo:)``: one too many where it
    /// stands, or in the way of a service waiting for its route, decision
    /// 297) but for its way there, which another train keeps, with a loop
    /// to cross at on that way (``crossingPlace(for:standingAt:on:memo:)``)
    /// that it can take the way to now. It is put on its empty run and
    /// leaves at once, in one step: a train put on a run it cannot start
    /// is no longer one its line can send anywhere else, and on the
    /// Pingtung Line one so held at Fangliao kept the trains behind it
    /// from their runs all evening. From the loop it goes on as any
    /// service at a passing place does (decision 58), or to the next loop
    /// (``settingOffToCross(memo:)``).
    ///
    /// At Taitung, laid with four tracks, the timetable stands five and six
    /// trains at once around noon, and the line's only depot is at
    /// Fangliao, 98 km of single track away: the way there is never free
    /// whole, so the trains that had ended their runs stayed on all four
    /// tracks, and the expresses crossed at Zhiben and Kangle waited
    /// outside for up to 52 minutes, marked stuck.
    mutating func emptyRunSettingOffForALoop(_ index: Int, of line: ServiceLine, from here: StationID, memo: inout DispatchMemo) -> Bool {
        guard !line.depots.isEmpty, !isInDepot(trains[index], of: line),
              runDepotEntryCandidates(of: line, memo: &memo).contains(index),
              let entry = runDepotEntry(of: line, index: index, memo: &memo), var leaving = entry.leaving,
              case .held = reservingDeparture(leaving, memo: &memo.directions)
        else { return false }
        leaving.isDeadheading = true
        guard let crossing = crossingPlace(for: leaving, standingAt: here, on: line, memo: &memo.directions) else { return false }
        var aside = leaving
        follow(crossing.path, &aside)
        let fastest = run(of: aside, length: crossing.path.distance)
        aside.times?.run = fastest
        guard case .granted(let granted) = reserving(aside, memo: &memo.directions) else { return false }
        // On its empty run, as the dispatcher sends a train into a depot.
        trains[index].trafficVisits = []
        trains[index].timetable = leaving.timetable
        trains[index].timetablePeriod = nil
        trains[index].execution = .waitingAtStop(0)
        trains[index].isDeadheading = true
        trains[index].isStandingAside = false
        trains[index].times = ServiceTimes(arrival: clock.now)
        logArrival(of: index)
        setOff(index, as: granted)
        serve(departureOf: granted.id, from: 0, distance: crossing.distance)
        return true
    }

    /// Decision 1674: whether `station`, an end of `line`, has a train
    /// standing on each of its platform tracks: the next train in finds
    /// none. Unlike ``endIsFull(_:of:)`` (decision 1157), whether or not a
    /// train is on its way in: on a single line the next one waits at a
    /// loop, its route not yet taken to the end.
    func everyTrackIsTaken(at station: StationID, of line: ServiceLine) -> Bool {
        guard !line.isRing, station == line.stops.first || station == line.stops.last else { return false }
        let tracks = Set(network.platforms(of: station).map(\.edge))
        guard !tracks.isEmpty else { return false }
        var taken: Set<TrackEdgeID> = []
        for other in trains where other.position != nil {
            for stretch in bodyStretches(of: other) { taken.insert(stretch.traversal.edge) }
        }
        return tracks.allSatisfy(taken.contains)
    }

    /// Decision 1752: whether a train of `line` on its way to end at
    /// `station` is due there before the next run of the line leaves it
    /// (or no run is left to leave): only then does a full end need a
    /// track now. A run that leaves first frees one, and the train with no
    /// run to take stays for a later run rather than going 98 km to the
    /// sidings and another coming back for that run. A train running late
    /// is due later by as much (``lateness(of:)``).
    func aTrainComesInBeforeOneLeaves(_ station: StationID, of line: ServiceLine, memo: inout DispatchMemo) -> Bool {
        guard let leaves = pendingRunStarts(of: line, from: station, paths: &memo.directions.paths).min() else { return true }
        for id in line.trains {
            guard let train = train(id: id), train.execution != nil, train.position != nil,
                  let last = train.timetable.last, last.station == station
            else { continue }
            var arrival = last.arrival.seconds
            if let late = lateness(of: id), late > 0 {
                arrival = arrival.addingReportingOverflow(late).overflow ? .max : arrival + late
            }
            if arrival <= leaves { return true }
        }
        return false
    }

    /// Decision 1752: `candidate`, a service of a single line (see
    /// ``isSingleLine(_:length:memo:)``) about to set off for stop `stop`,
    /// with block sections, kept from its way only because the berth it
    /// would stand on lies on the route of a train coming the other way
    /// that holds part of that route yet (decision 562, see
    /// ``followerCutOff(by:routeStretches:memo:)``): given its way to
    /// another berth of the station instead, off that route, which it can
    /// take whole now, or `nil`. The shortest such way, no more than
    /// ``detourAllowance`` longer than its own, borrowing no track against
    /// another train's planned direction (decision 57), from where it can
    /// go on to its next call (``goesOn(_:along:stop:paths:)``).
    ///
    /// That is how a single line crosses its trains: one stands on the
    /// loop, the other runs through on the track beside it. Before, the
    /// train for the loop was only given the other track when the first
    /// was held already (decision 57); with the train coming at it still
    /// 80 km off, its route held 14 km ahead of it at most (decision
    /// 1125), nothing held the berth, and the train waited at the stop
    /// before until that one had come all the way. On the South-Link Line
    /// the 10:14 out of Taitung, calling next at Zhiben 12 km on, waited so
    /// for an empty train from Fangliao's sidings bound for Zhiben's main
    /// track, and was dropped at 10:44.
    func takingTheLoopsOtherTrack(_ candidate: Train, stop: Int, cycle: Int64, memo: inout DirectionMemo) -> Train? {
        guard isTrafficControlEnabled, blockSections, let position = candidate.position,
              let line = assignedLine(of: candidate.id, memo: &memo), line.hasRuns,
              isSingleLine(line, length: candidate.length, memo: &memo.paths),
              followerCutOff(by: candidate, memo: &memo) != nil
        else { return nil }
        let station = candidate.timetable[stop].station
        let own = routeLength(of: candidate)
        let (limit, long) = own.addingReportingOverflow(Self.detourAllowance)
        let blocked = blockedTrack(except: candidate.id, holders: trackHolders(memo: &memo))
        let forbidden = opposingServiceTraversals(for: candidate, memo: &memo)
        let following = followingIndex(memo: &memo)
        var best: (train: Train, distance: Int64)?
        for berth in berths(of: station, length: candidate.length) {
            guard let way = path(from: position, toStation: station, length: candidate.length, avoiding: blocked, forbidden: forbidden, only: berth),
                  way.distance > 0, long || way.distance <= limit, way.distance < best?.distance ?? .max,
                  goesOn(candidate, along: way, stop: stop, paths: &memo.paths)
            else { continue }
            let other = rerouted(candidate, along: way, stop: stop, cycle: cycle)
            // Nowhere on the route of a train that holds only part of its
            // own yet: on track such a train is still to come along, the
            // two would meet between loops.
            let stretches = routeStretches(of: other).stretches
            let track = resources(covering: stretches) + foulingNodes(covering: stretches)
            guard !trains.indices.contains(where: { place in
                guard trains[place].id != candidate.id, let entry = following.entries[place] else { return false }
                return track.contains(where: entry.cover.contains)
            }), case .granted(let granted) = reserving(other, memo: &memo)
            else { continue }
            best = (granted, way.distance)
        }
        return best?.train
    }

    /// Decision 1674: the stop of `line` just past the last one, from its
    /// stop `from` on, whose platforms the way `edges` runs through, one
    /// way along the line or the other; `nil` where the way runs through
    /// none next to `from`. An empty run into a depot does not call at the
    /// line's stops, and its depot is not one of them.
    func stopPast(_ from: Int, along edges: [TrackEdgeID], on line: ServiceLine) -> Int? {
        let way = Set(edges)
        for step in [1, -1] {
            var next = from + step
            var last: Int?
            while line.stops.indices.contains(next), network.platforms(of: line.stops[next]).contains(where: { way.contains($0.edge) }) {
                last = next
                next += step
            }
            if let last { return last + step }
        }
        return nil
    }
}
