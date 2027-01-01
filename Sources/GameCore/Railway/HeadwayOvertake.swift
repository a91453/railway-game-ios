// Decision 366: a train of a line that runs at a headway stands aside for a
// faster one behind it. Each trip's times are worked out when it is sent out
// and drift from what happens, and an express sent out just behind a stopping
// train meets it within a call that has no siding, where decision 59's
// overtake (two points with the order swapped) finds nothing to plan.

extension GameWorld {
    /// Decision 366: for two services each a trip of a line without runs,
    /// running the same way along the same track, the overtake their trips'
    /// actual progress calls for. A service is later than its trip by what
    /// it last did (its arrival at the call it waits at, or its departure
    /// from the call it left), and runs to time from there; trains on one
    /// track keep their order until a siding. When the one behind would
    /// reach a point before the one ahead has left it, the one ahead waits
    /// at the last point with a siding before then, or else the first after
    /// within 25 km, until the other has actually passed and 30 seconds
    /// more (decision 59's release), and at most
    /// ``timetabledOvertakeHold`` past when it would have left. The
    /// siding is decision 60's, so it never borrows a track a service runs
    /// the other way. Trip times are not changed, and a point a decision 59
    /// wait already holds is left to it.
    func planHeadwayOvertakes(_ plan: inout TrafficPlan, index known: TrafficPointIndex? = nil) {
        // Decision 1199 (TICK-PERF): `progress` and `followsRealTimetable`
        // are worked out once a service.
        var headway: Set<TrainID> = []
        for line in lines {
            for service in 0..<line.serviceCount { headway.formUnion(line.trains(ofService: service)) }
        }
        // By service (decision 2543: no dictionary); `nil` for one not
        // paired.
        var progresses = [HeadwayProgress?](repeating: nil, count: plan.services.count)
        var eligible = 0
        for s in plan.services.indices {
            guard headway.contains(plan.services[s].train.id), plan.services[s].train.timetablePeriod == nil,
                  !plan.services[s].train.isDeadheading, let progress = self.progress(of: plan.services[s]) else { continue }
            progresses[s] = progress
            eligible += 1
        }
        guard eligible >= 2 else { return }
        // Decision 2543: the services with a point at `slow`'s station,
        // and which point, from the plan's points by station (in service
        // then point order, the order the services were paired in)
        // instead of an index of every point built again for each plan.
        let index = known ?? TrafficPointIndex(plan)
        let real = plan.services.indices.map { progresses[$0] != nil && followsRealTimetable(plan.services[$0].train) }
        var proposals: [(slow: Int, point: Int, wait: ScheduledTrafficWait, pass: Int64)] = []
        for slow in plan.services.indices {
            guard let lp = progresses[slow] else { continue }
            let found = index.points(at: plan.services[slow].points[lp.point].station)
            var next = 0
            while next < found.count {
                // The fast one's first point there from where it is on.
                let fast = found[next].service, fp = progresses[fast]
                var start: Int?
                while next < found.count, found[next].service == fast {
                    if start == nil, let fp, found[next].point >= fp.point { start = found[next].point }
                    next += 1
                }
                guard fast != slow, let fp, let start,
                      let proposal = headwayOvertake(&plan, slow: slow, lp, fast: fast, fp, start: start,
                                                     timetabled: real[slow] || real[fast], index: index) else { continue }
                // One wait at a point: for the train that comes first.
                if let old = proposals.firstIndex(where: { $0.slow == slow && $0.point == proposal.point }) {
                    if proposal.pass < proposals[old].pass { proposals[old] = (slow, proposal.point, proposal.wait, proposal.pass) }
                } else {
                    proposals.append((slow, proposal.point, proposal.wait, proposal.pass))
                }
            }
        }
        for proposal in proposals {
            let wait = proposal.wait
            guard !plan.waits.contains(where: { $0.train == wait.train && $0.station == wait.station && $0.stop == wait.stop && $0.cycle == wait.cycle }) else { continue }
            plan.waits.append(wait)
        }
    }

    /// Where a service is along its points (see ``progress(of:)``).
    typealias HeadwayProgress = (point: Int, waiting: Bool, late: Int64)

    /// The services of `plan` ``planHeadwayOvertakes(_:)`` pairs: trips
    /// of a line, not deadheading, placed at a call.
    func headwayEligible(_ plan: TrafficPlan) -> [Int] {
        var headway: Set<TrainID> = []
        // Decision 542: and of lines with runs (decision 133), whose real
        // timetables decision 59 and 294 plan by, from where the trains
        // actually are once one runs late.
        for line in lines {
            for service in 0..<line.serviceCount { headway.formUnion(line.trains(ofService: service)) }
        }
        return plan.services.indices.filter { s in
            let train = plan.services[s].train
            return headway.contains(train.id) && train.timetablePeriod == nil && !train.isDeadheading && progress(of: plan.services[s]) != nil
        }
    }

    /// Where `service` is along its points, from what it last did: the
    /// point of the call it waits at or last left, whether it still waits
    /// there, and how many seconds later than its trip it is (none when
    /// early). `nil` without a call to place it at.
    func progress(of service: TrafficService) -> (point: Int, waiting: Bool, late: Int64)? {
        let train = service.train
        guard let execution = train.execution, let times = train.times else { return nil }
        switch execution {
        case .waitingAtStop(let stop, let cycle):
            guard let point = service.points.firstIndex(where: { $0.calls && $0.stop == stop && $0.cycle == cycle }) else { return nil }
            return (point, true, max(0, times.arrival.seconds - train.scheduledArrival(of: stop, cycle: cycle).seconds))
        case .travellingToStop(let stop, let cycle):
            guard stop > 0, let departure = times.departure,
                  let point = service.points.firstIndex(where: { $0.calls && $0.stop == stop - 1 && $0.cycle == cycle }) else { return nil }
            return (point, false, max(0, departure.seconds - train.scheduledDeparture(of: stop - 1, cycle: cycle).seconds))
        }
    }

    /// Decision 366: the wait of `slow` (at `lp`) for `fast` (at `fp`)
    /// behind it (see ``planHeadwayOvertakes(_:)``), the point it is at,
    /// and when `fast` is expected to pass there; `nil` when there is none.
    /// `start` is the fast one's first point, from where it is on, at the
    /// slow one's station.
    ///
    /// Decision 2543: every test below reads the plan and changes nothing
    /// of it but what it keeps, so their order does not change the answer.
    /// The times come first: nearly every pair is two trains of which one
    /// never catches the other, and whole numbers tell.
    func headwayOvertake(_ plan: inout TrafficPlan, slow s: Int, _ lp: HeadwayProgress, fast f: Int, _ fp: HeadwayProgress, start: Int,
                         timetabled: Bool, index: TrafficPointIndex? = nil) -> (point: Int, wait: ScheduledTrafficWait, pass: Int64)? {
        guard let arrived = plan.services[s].train.times?.arrival else { return nil }
        // The headway overtakes never move a point, so these stay as they
        // are in the plan.
        let l = plan.services[s].points, x = plan.services[f].points
        let at = l[lp.point]
        // Behind: it cannot come past the call while the slow one stands
        // on the track there, so it comes after the slow one arrived. Two
        // waiting at one call leave in their trips' order; of two that have
        // left it, the later is behind.
        if start == fp.point, fp.waiting {
            guard !lp.waiting || at.departure + lp.late < x[start].departure + fp.late else { return nil }
        } else if start == fp.point {
            guard !lp.waiting, let left = plan.services[s].train.times?.departure, let followed = plan.services[f].train.times?.departure,
                  left < followed else { return nil }
        }
        // The first point the fast one would reach before the slow one has
        // left it, within 25 km. Decision 542: of a line with runs, a point
        // the fast one would also leave first, and go on from. Two runs of
        // one stopping pattern both standing at the terminus they start
        // from are not an overtake (the one behind comes in before the one
        // ahead leaves, but leaves after it), nor is a run that ends there.
        // L6-5: either of the two, as a line of the player's at a headway
        // can share track with one of runs.
        // The points both run through next are the same number of points
        // on from `lp.point` and from `start`.
        var caught: Int?
        var look: Int64 = 0
        for n in 0..<min(l.count - lp.point, x.count - start) {
            let i = lp.point + n, j = start + n
            if n > 0 {
                guard l[i].station == x[j].station else { break }
                look += l[i].distance
                if look > 25 * 64_000 { break }
            } else if !lp.waiting { continue }
            let leaves = l[i].departure + lp.late
            if x[j].arrival + fp.late < leaves, !timetabled || (x[j].departure + fp.late < leaves && j + 1 < x.count) { caught = n; break }
        }
        guard let caught else { return nil }
        // The fast one's point at the slow one's call is on the same track
        // (or the straight through track beside the slow one's loop), not
        // yet passed, and so are the points from there to the catch.
        guard sameTrafficCorridor(&plan, s, lp.point, f, start),
              !plan.services[f].train.trafficVisits.contains(where: { $0.station == at.station && $0.stop == x[start].stop && $0.cycle == x[start].cycle && $0.departure != nil }),
              start == fp.point || x[start].arrival + fp.late >= arrived.seconds || keptBehind(s, lp, f, fp, start, plan: &plan)
        else { return nil }
        for n in 0..<caught {
            guard sameTrafficCorridor(&plan, s, lp.point + n + 1, f, start + n + 1) else { return nil }
        }
        // The slow one's route is chosen as it leaves a call, so it can
        // stand aside only beyond the call it waits at or left, or at that
        // call if it already stands on a siding there. Decision 542: or on
        // the way to the call it travels to: the route it set off on may
        // already go to a siding there (the wait was planned before it
        // left), or it turns aside while it still can (see
        // ``standingAsideOnTheWay(_:plan:memo:)``).
        let slow = plan.services[s].train
        func choosable(_ n: Int) -> Bool {
            guard n == 0 else { return l[lp.point + n].stop > at.stop }
            guard lp.waiting, case .onEdge(let standing, _)? = slow.position else { return false }
            // Decision 542: off the straight track and off the passing
            // train's track, so the fast train passes unobstructed.
            return standing.edge != x[start].berth.traversal.edge && standing.edge != keptStraightBerth(&plan, service: s, at: lp.point).traversal.edge
        }
        func usable(_ n: Int) -> Bool {
            let i = lp.point + n
            return choosable(n) && trafficHasSiding(at: l[i], train: slow, known: &plan.hasSiding)
                && overtakeTrackFree(&plan, service: s, at: i, departure: max(l[i].departure, x[start + n].departure + fp.late - lp.late + 30), index: index)
        }
        var chosen = stride(from: caught, through: 0, by: -1).first(where: usable)
        if chosen == nil {
            var ahead: Int64 = 0
            var n = caught + 1
            while lp.point + n < l.count, start + n < x.count, l[lp.point + n].station == x[start + n].station {
                ahead += l[lp.point + n].distance
                if ahead > 25 * 64_000 { break }
                guard sameTrafficCorridor(&plan, s, lp.point + n, f, start + n) else { break }
                if usable(n) { chosen = n; break }
                n += 1
            }
        }
        guard let chosen else { return nil }
        let p = l[lp.point + chosen], q = x[start + chosen]
        let wait = ScheduledTrafficWait(train: slow.id, station: p.station, stop: p.stop, cycle: p.cycle,
                                        other: plan.services[f].train.id, otherStop: q.stop, otherCycle: q.cycle,
                                        kind: .overtake, departure: GameTime(seconds: p.departure), clearance: 30,
                                        hold: Self.timetabledOvertakeHold)
        return (lp.point + chosen, wait, q.arrival + fp.late)
    }

    /// Whether point `i` of service `a` and point `j` of service `b` (at the
    /// same station) share the same directional corridor: either the exact
    /// same berth traversal, or the same straight main-line berth (such as a
    /// calling train on a station side loop beside a passing train on the
    /// central through track).
    func sameTrafficCorridor(_ plan: inout TrafficPlan, _ a: Int, _ i: Int, _ b: Int, _ j: Int) -> Bool {
        let pa = plan.services[a].points[i], pb = plan.services[b].points[j]
        if pa.berth.traversal == pb.berth.traversal { return true }
        guard keepLeft, pa.station == pb.station, pa.calls != pb.calls else { return false }
        return keptStraightBerth(&plan, service: a, at: i).traversal == keptStraightBerth(&plan, service: b, at: j).traversal
    }
}

extension GameWorld {
    /// Decision 542: whether `x` (the fast one, at `fp`, its point at the
    /// slow one's call `start`) is behind `l` (the slow one, waiting at its
    /// call `lp`) although its times say it would have passed that call
    /// before the slow one came: it waits, or set off later than the slow
    /// one would have, at the call it is at or last left, which the slow one
    /// passed on its way, and from there both run along the same track
    /// through the same stations, none of them with a siding the fast one
    /// could have passed it at. Trains on one track keep their order; an
    /// express held up behind a stopping train is as late as that, not as
    /// its own departure says.
    func keptBehind(_ s: Int, _ lp: (point: Int, waiting: Bool, late: Int64), _ f: Int,
                    _ fp: (point: Int, waiting: Bool, late: Int64), _ start: Int, plan: inout TrafficPlan) -> Bool {
        let l = plan.services[s], x = plan.services[f]
        let from = x.points[fp.point]
        guard lp.waiting, let back = l.points[..<lp.point].lastIndex(where: { $0.station == from.station }),
              start - fp.point == lp.point - back else { return false }
        for k in 1...(lp.point - back) {
            let a = l.points[back + k], b = x.points[fp.point + k]
            guard a.station == b.station, sameTrafficCorridor(&plan, s, back + k, f, fp.point + k) else { return false }
            if k < lp.point - back, trafficHasSiding(at: a, train: l.train, known: &plan.hasSiding) { return false }
        }
        if fp.waiting { return true }
        guard let left = x.train.times?.departure else { return false }
        return left.seconds > l.points[back].departure + lp.late
    }

    /// Decision 542: `train`, travelling to its next call, turned aside for
    /// an overtake decision 366, 294 or 542 has it wait for on the way (one
    /// with a ``ScheduledTrafficWait/hold``), when the way it is on would
    /// stand it on the straight track the faster train comes along, or run
    /// it through the station it waits at: along its scheduled way from
    /// where it is now (see ``scheduledPath(for:from:to:plan:memo:)``), its
    /// run kept, with the reservation traffic control gives it, or the train
    /// holding track it needs. `nil` when there is no such wait, or no other
    /// way to a berth off the straight track there (it has passed the
    /// turnout), and for a train of a line with runs (decision 133): on the
    /// TRA demo's day with traffic control on, turning those aside on the
    /// way jammed the line from the afternoon on (decision 542's results).
    func standingAsideOnTheWay(_ train: Train, plan: TrafficPlan, memo: inout DirectionMemo) -> Reserving? {
        guard isTrafficControlEnabled, !followsRealTimetable(train), case .travellingToStop(let stop, let cycle)? = train.execution,
              let position = train.position, case .onEdge(let traversal, _) = position,
              let wait = plan.waits.first(where: { $0.train == train.id && $0.kind == .overtake && $0.hold != nil && $0.stop == stop && $0.cycle == cycle }),
              !train.trafficVisits.contains(where: { $0.station == wait.station && $0.stop == stop && $0.cycle == cycle }),
              let s = plan.services.firstIndex(where: { $0.train.id == train.id }),
              let j = plan.services[s].points.firstIndex(where: { $0.station == wait.station && $0.stop == stop && $0.cycle == cycle })
        else { return nil }
        let call = train.timetable[stop].station
        let straight = trafficStraightBerth(plan.services[s], at: j).traversal.edge
        let end = train.movement.remainingEdges.last ?? traversal.edge
        // Already bound for a berth off the straight track there.
        if wait.station == call, end != straight { return nil }
        guard let chosen = scheduledPath(for: train, from: position, to: call, plan: plan, memo: &memo) else { return nil }
        let chosenEnd = chosen.path.traversals.last?.edge ?? traversal.edge
        guard chosenEnd != straight, chosenEnd != end || chosen.path.end != train.movement.end,
              network.platforms(of: wait.station).contains(where: { $0.edge == chosenEnd })
        else { return nil }
        var moved = train
        follow(chosen.path, &moved)
        return reserving(moved, following: blockSections, memo: &memo)
    }
}

extension GameWorld {
    /// Decision 542: `train`, travelling to its next call and due to pass a
    /// station on the way where another train stands aside for it (a wait
    /// of decision 366, 294 or 542, one with a
    /// ``ScheduledTrafficWait/hold``) along a berth off that station's
    /// straight track (keeping left, decision 202, took it there when it
    /// set off, before the wait was planned), turned onto its scheduled way
    /// from where it is now, which keeps to the straight track there (see
    /// ``scheduledPath(for:from:to:plan:memo:)``, decision 526): its run
    /// kept, with the reservation traffic control gives it, or the train
    /// holding track it needs. `nil` when there is no such station, or no
    /// such way. Unlike ``standingAsideOnTheWay(_:plan:memo:)`` it is for
    /// trains of lines with runs too: the express of a run whose way goes
    /// through the loop the stopping train stands aside in would otherwise
    /// stop behind it there (`LiveOvertakeTests`).
    func keepingStraightOnTheWay(_ train: Train, plan: TrafficPlan, memo: inout DirectionMemo) -> Reserving? {
        guard isTrafficControlEnabled, case .travellingToStop(let stop, let cycle)? = train.execution,
              let position = train.position, case .onEdge(let traversal, _) = position,
              plan.waits.contains(where: { $0.other == train.id && $0.hold != nil && $0.otherStop == stop && $0.otherCycle == cycle }),
              let s = plan.services.firstIndex(where: { $0.train.id == train.id }) else { return nil }
        let service = plan.services[s]
        let ahead = Set(train.movement.remainingEdges)
        guard let j = service.points.indices.first(where: { j in
            let p = service.points[j]
            guard !p.calls, p.stop == stop, p.cycle == cycle,
                  plan.waits.contains(where: { $0.other == train.id && $0.kind == .overtake && $0.hold != nil && $0.station == p.station && $0.otherStop == stop && $0.otherCycle == cycle }),
                  !train.trafficVisits.contains(where: { $0.station == p.station && $0.stop == stop && $0.cycle == cycle }) else { return false }
            return network.platforms(of: p.station).contains { ahead.contains($0.edge) }
        }) else { return nil }
        let straight = trafficStraightBerth(service, at: j).traversal.edge
        guard straight != traversal.edge, !ahead.contains(straight),
              let chosen = scheduledPath(for: train, from: position, to: train.timetable[stop].station, plan: plan, memo: &memo),
              chosen.path.traversals.contains(where: { $0.edge == straight })
        else { return nil }
        var moved = train
        follow(chosen.path, &moved)
        return reserving(moved, following: blockSections, memo: &memo)
    }
}
