// Depots of lines with runs (ARCHITECTURE decision 221). A line with runs
// (decision 133) sends a train out at a run's times from where it stands,
// so its depots work by its runs, not its headway and window as decision
// 209's do: a train waiting where no run of its line leaves for a while
// runs empty to the depot it reaches soonest, and a train runs empty out of
// the depot nearest a stop in time for a run that would find none there.
// The rest is decision 209's: the empty run (decision 172), the sidings no
// service runs over, what a train in a depot pays.

extension GameWorld {
    /// How far ahead a line with runs looks for a run a waiting train could
    /// take before it sends the train to a depot (decision 221): two hours,
    /// as the high-speed demo's sets wait at an end for their next run
    /// (decision 197); a train that turns round within the hour stays.
    static let runDepotLookahead: Int64 = 2 * GameTime.secondsPerHour

    /// Decision 609: how far ahead a line with runs, under traffic control,
    /// looks to tell a waiting train one too many though runs leave where
    /// it waits within ``runDepotLookahead``: an hour, as a train out of
    /// the depot comes in well within it for a run it would miss.
    static let runDepotSurplusLookahead: Int64 = GameTime.secondsPerHour

    /// Decision 609: whether `station`, a stop of `line` counted `way` round
    /// (see ``runWays(of:)``), tells a waiting train one too many by the
    /// runs of the next ``runDepotSurplusLookahead``: on a ring either way
    /// (KLRT-SPARE); off a ring, at every stop without block sections, and
    /// with them at the stops between the line's two ends only.
    ///
    /// WENHU-LATE: with block sections, counted at every stop, the Wenhu
    /// line's runs were later. Decision 948: counted at no stop, a train
    /// with nothing to do stood on a through platform of the Taoyuan
    /// Airport MRT's Terminal 2 from the morning to the evening, the
    /// expresses turning back there held the other platform eight minutes
    /// each, and the trains bound west waited at Terminal 1 behind them,
    /// later and later through the afternoon peak. At a line's end a train
    /// between runs stands where the next run leaves, and the first runs of
    /// the morning there count on the trains left overnight.
    static func countsSurplus(on line: ServiceLine, at station: StationID, way: RingDirection?, blockSections: Bool) -> Bool {
        guard way == nil else { return line.isRing }
        return !blockSections || (station != line.stops.first && station != line.stops.last)
    }

    /// The first departures, in seconds, of `line`'s runs that leave from
    /// `station`, have not sent a train out on their day and may still:
    /// those of the days ``LineRun/latestDispatch`` behind to tomorrow (as
    /// ``ServiceLine/dueRuns(at:)`` looks), but those whose last moment
    /// to leave has passed. With `way` (decision 535), only the runs that
    /// go that way round a ring.
    func pendingRunStarts(of line: ServiceLine, from station: StationID, way: RingDirection? = nil) -> [Int64] {
        let now = clock.now.seconds
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        var starts: [Int64] = []
        for (index, run) in line.runs.enumerated() where line.stops[run.from] == station && (way == nil || run.way == way) && line.sends(run) {
            for day in (today - 2)...(today + 1) where day >= 0 && run.runs(onDay: day) && (line.runDays[index] ?? -1) < day && run.fits(onDay: day) {
                let start = run.start(onDay: day)
                if start + LineRun.latestDispatch >= now { starts.append(start) }
            }
        }
        return starts
    }

    /// Decision 535: the ways round a ring with runs that a stop's trains
    /// and runs are counted by, each on its own, as a train goes on round
    /// the way it faces; on any other line one, `nil`, for both.
    func runWays(of line: ServiceLine) -> [RingDirection?] {
        line.isRing ? [.inner, .outer] : [nil]
    }

    /// `line`'s trains without a service waiting at `station`, in ID
    /// order: placed, with a rate above 0, stopped there; with `way`
    /// (decision 535), those facing that way round the ring, and those
    /// facing the other way that its runs from there do not need (one
    /// each, in ID order), which take a run this way turned round rather
    /// than leave it to a train out of the depot, or go in when none does.
    ///
    /// Decision 1306: which way a train faces is asked with the paths kept
    /// in `paths`, and the other way's runs are found from the index of
    /// the line's runs there (see ``pendingRunStarts(of:from:way:paths:)``).
    private func runTrainsWaiting(of line: ServiceLine, at station: StationID, way: RingDirection? = nil, paths: inout PathMemo) -> [Int] {
        let waiting = line.trains.compactMap { id -> Int? in
            guard let index = trainIndexFast(of: id) else { return nil }
            let train = trains[index]
            guard train.execution == nil, train.placement != nil, train.movement.rate > 0, isStopped(train, at: station) else { return nil }
            return index
        }
        guard let way, let stop = line.stops.firstIndex(of: station) else { return waiting }
        var facing: Set<Int> = []
        for index in waiting where facesRingWay(trains[index].placement!, way, on: line, at: stop, paths: &paths) { facing.insert(index) }
        let needed = pendingRunStarts(of: line, from: station, way: way == .inner ? .outer : .inner, paths: &paths).count
        let spare = Set(waiting.filter { !facing.contains($0) }.dropFirst(needed))
        return waiting.filter { facing.contains($0) || spare.contains($0) }
    }

    /// Decision 535: whether `train`, on its way to end its timetable at a
    /// stop of ring `line`, stands there facing `way`: a run of the line
    /// that ends there going that way, or an empty run, which is counted
    /// either way (where it stops decides, and it is not known yet).
    private func arrives(_ train: Train, on line: ServiceLine, facing way: RingDirection) -> Bool {
        let count = train.timetable.count
        guard !train.isDeadheading, count >= 2,
              let last = line.stops.firstIndex(of: train.timetable[count - 1].station),
              let before = line.stops.firstIndex(of: train.timetable[count - 2].station)
        else { return true }
        return (last == (before + 1) % line.stops.count) == (way == .inner)
    }

    /// When each of `line`'s trains for `station` can take a run there,
    /// earliest first: now for those waiting there, and for those on their
    /// way to end there, running a service or empty, their arrival. Under
    /// traffic control that arrival is put back by how late the train runs
    /// now (``lateness(of:)``): a train hours behind its timetable, held
    /// for its route, is not there for the run it would have taken, and a
    /// train out of the depot takes the run instead.
    /// With `way` (decision 535), those that face it round the ring.
    func runTrainsReady(of line: ServiceLine, at station: StationID, way: RingDirection? = nil, paths: inout PathMemo) -> [Int64] {
        var times = runTrainsWaiting(of: line, at: station, way: way, paths: &paths).map { _ in clock.now.seconds }
        for id in line.trains {
            guard let train = train(id: id), train.execution != nil, let last = train.timetable.last, last.station == station,
                  way.map({ arrives(train, on: line, facing: $0) }) ?? true else { continue }
            var arrival = last.arrival.seconds
            if isTrafficControlEnabled, let late = lateness(of: id), late > 0 {
                arrival = arrival.addingReportingOverflow(late).overflow ? .max : arrival + late
            }
            times.append(arrival)
        }
        return times.sorted()
    }

    /// Decision 1821: the first of `starts` that finds no train of `ready`
    /// (as ``runsWithoutTrains(_:ready:)`` counts them), or `nil`.
    static func firstRunWithoutTrain(_ starts: [Int64], ready: [Int64]) -> Int64? {
        var next = 0
        for start in starts.sorted() {
            if next < ready.count, ready[next] <= start {
                next += 1
            } else {
                return start
            }
        }
        return nil
    }

    /// How many of the runs leaving at `starts` find no train of `ready`
    /// (when each can take one, earliest first) there by their first
    /// departure, each train taking the earliest run it can.
    static func runsWithoutTrains(_ starts: [Int64], ready: [Int64]) -> Int {
        var next = 0, missing = 0
        for start in starts.sorted() {
            if next < ready.count, ready[next] <= start {
                next += 1
            } else {
                missing += 1
            }
        }
        return missing
    }

    /// Decision 954: how far an end of a line must be from the nearest of
    /// its depots, by the empty run out, to keep trains overnight for its
    /// first runs (see ``dawnRunsKept(of:at:for:memo:)``): 20 minutes.
    /// Taipei Main Station is 22 from Luzhu; the other ends measured were
    /// 17 (Hong Kong, from Siu Ho Wan) or less, where trains out of the
    /// depot are there in time, and keeping trains at them moved the
    /// Tung Chung and South Island lines' morning peaks later.
    static let dawnKeepDepotRun: Int64 = 20 * GameTime.secondsPerMinute

    /// Decision 954: how many of `line`'s trains waiting at `station` an
    /// end of the line keeps through the night for its first runs of the
    /// morning there, with block sections; 0 at any other stop, on a
    /// ring, without block sections or while the next run to leave there
    /// is not one of them. Those first runs are the runs from `station`
    /// before the first train to come in on a run from the line's other
    /// end: a train arriving on a run that began between the ends, in
    /// the morning one just out of a depot, is not counted on. Counted
    /// from now, run by run (each train arriving takes the next run out
    /// after a terminal's least dwell), as the most by which the runs
    /// leaving outnumber the trains arriving; at most one a track of the
    /// station the train fits. Only while no such arrival comes within
    /// ``runDepotLookahead`` before the next run to leave (through the
    /// day the look ahead keeps a stop's trains), and only where the
    /// empty run out of the nearest depot with a train in it takes
    /// ``dawnKeepDepotRun`` or longer.
    ///
    /// On the Taoyuan Airport MRT under the realistic rules, the trains
    /// left at Taipei Main Station overnight were those that came in once
    /// Luzhu's sidings were full, three or two as the day had gone. The
    /// runs from Taipei from 06:15 took the trains of the runs that began
    /// at Chang Gung Memorial Hospital and Taishan at 05:56 to 05:58,
    /// each out of Luzhu one behind another (decision 841), and left 5 to
    /// 12 minutes late; with two kept, 11 runs were late. Without block
    /// sections, where an end counts a train one too many by the hour
    /// (decision 609), the same rule left Taipei's runs 5 to 12 minutes
    /// late from 09:00 to 17:00 instead.
    func dawnRunsKept(of line: ServiceLine, at station: StationID, for train: Train, memo: inout DispatchMemo) -> Int {
        guard blockSections, !line.isRing, let first = line.stops.first, let last = line.stops.last, first != last,
              station == first || station == last
        else { return 0 }
        let other = station == first ? last : first
        let now = clock.now.seconds
        let starts = pendingRunStarts(of: line, from: station, paths: &memo.directions.paths).sorted()
        guard let next = starts.first else { return 0 }
        // When a train coming in on a run from the other end, by the
        // timetable, could take a run out: a terminal's least dwell
        // after it arrives.
        //
        // Decision 1270: not on a run of a day before the line's first
        // (``LineAcquisition/opens``): a line bought from 04:00 on runs
        // from tomorrow, its runs of today are marked done and none of
        // them left. Counted, the Mizuho and Sakura through trains'
        // runs of the day into Kokura made the two sets placed there
        // for the first runs of the next morning two too many: they
        // were sent 150 km to Kumamoto's depot, or waited for a siding
        // there all day, marked stuck.
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        let opens = max(0, acquisitions.first { $0.line == line.id }?.opens ?? 0)
        var arrivals: [Int64] = []
        for run in line.runs where line.stops[run.to] == station && line.stops[run.from] == other && line.sends(run) {
            guard let arrival = run.times.last?.arrival else { continue }
            for day in (today - 1)...(today + 1) where day >= opens && run.runs(onDay: day) && run.fits(onDay: day) {
                arrivals.append(day * GameTime.secondsPerDay + arrival + ServiceDwell.terminalMinimum)
            }
        }
        arrivals.sort()
        func coveredSoon(_ start: Int64) -> Bool {
            arrivals.contains { $0 <= start && $0 > start - Self.runDepotLookahead }
        }
        guard !coveredSoon(next) else { return 0 }
        var needed = 0, arrived = 0
        var coming = arrivals.firstIndex { $0 > now } ?? arrivals.count
        for (out, start) in starts.prefix(while: { !coveredSoon($0) }).enumerated() {
            while coming < arrivals.count, arrivals[coming] <= start {
                arrived += 1
                coming += 1
            }
            needed = max(needed, out + 1 - arrived)
        }
        guard needed > 0 else { return 0 }
        // Near a depot, trains out of it are there in time. With no train
        // of the line in a depot, the way there is this train's own.
        let run = runPullOut(of: line, to: station, memo: &memo)?.trip.deadhead
            ?? emptyRun(of: line, for: train, to: line.depots, paths: &memo.directions.paths)?.deadhead
            // Decision 1701: or the way round by a stop it turns back at.
            ?? turnBackRun(of: line, for: train, to: line.depots, paths: &memo.directions.paths)?.deadhead
        if let run, run.seconds + run.onward < Self.dawnKeepDepotRun { return 0 }
        let tracks = Set(berths(of: station, length: train.length).map(\.traversal.edge)).count
        return min(needed, tracks)
    }

    // MARK: - Into the depot

    /// The train of `line`, a line with runs and depots, to send into a
    /// depot now, with its empty run to the one it reaches soonest, or
    /// `nil` (decision 221). Of its trains without a service waiting at a
    /// station other than its depots: one where no run of the line leaves,
    /// or, where more wait than runs leave within
    /// ``runDepotLookahead``, the last in ID order. Under traffic control it
    /// must be able to take its route now, and a train that came out of a
    /// depot to the stop stays while a run from there is due (decision
    /// 296); and while none is due, a train in the way of a service
    /// waiting for its route (see ``trainsInTheWay(memo:)``) goes in too,
    /// however soon its next run there (decision 297).
    func runTrainEnteringDepot(of line: ServiceLine, memo: inout DispatchMemo) -> (index: Int, trip: LineTrip)? {
        for index in runDepotEntryCandidates(of: line, memo: &memo) {
            // Decision 1701: not one that turned back out of a depot for a
            // run that still wants it.
            if turnedBackForARun(of: line, index: index, memo: &memo) { continue }
            guard let entry = runDepotEntry(of: line, index: index, memo: &memo) else { continue }
            if isTrafficControlEnabled, let leaving = entry.leaving, case .held = reservingDeparture(leaving, memo: &memo.directions) {
                continue
            }
            // Decision 1911: nor ahead of a run it would hold back.
            if let leaving = entry.leaving, let run = entry.trip.deadhead,
               emptyRunWaits(leaving, of: line, lead: Self.lead(of: run), memo: &memo.directions) { continue }
            return (index, entry.trip)
        }
        guard !line.depots.isEmpty, line.hasRuns, clock.now.seconds >= 0 else { return nil }
        return makingWay(of: line, memo: &memo.directions)
    }

    /// The empty run ``runTrainEnteringDepot(of:memo:)`` would send
    /// `trains[index]`, of `line`, into a depot on, and the train as it
    /// would leave on it, whether or not its route is free; `nil` where it
    /// has none.
    func runDepotEntry(of line: ServiceLine, index: Int, memo: inout DispatchMemo) -> (trip: LineTrip, leaving: Train?)? {
        guard var trip = emptyRun(of: line, for: trains[index], to: line.depots, paths: &memo.directions.paths) else {
            // Decision 1701: with no way into any depot, to a stop it
            // turns back at for one.
            return turnBackDepotEntry(of: line, index: index, memo: &memo)
        }
        // Decision 280: only with a siding for it; without one it
        // stays where it waits. Decision 547: with traffic control off
        // too, where it ran onto a siding a train stood on and stood
        // behind it for good.
        // Decision 556, continued (TYMCLIST9): a train in the way of a
        // service waiting for its route (decision 297), when the depot
        // it reaches soonest has none, goes to the one it reaches
        // soonest of those that do. On the Taoyuan Airport MRT,
        // Luzhu's sidings were full each night and Qingpu's half
        // empty, and trains that had ended their runs at the airport
        // terminals stood on the berths the last services were bound
        // for. Only such a train: one merely one too many still waits
        // for the depot it reaches soonest, as long empty runs across
        // the line to the other one jammed the evening under the
        // realistic rules.
        if let depot = trip.deadhead?.to, !depotHasRoom(depot, for: trains[index], paths: &memo.directions.paths) {
            guard let other = otherDepotRun(of: line, for: trains[index], besides: depot, memo: &memo.directions) else { return nil }
            trip = other
        }
        return (trip, firstDeparture(of: trains[index], on: trip, calling: line.stops))
    }

    /// The trains ``runTrainEnteringDepot(of:memo:)`` would send into a
    /// depot, by index, in the order it tries them, before it asks for an
    /// empty run, a siding (decision 280) or a route: shared with
    /// ``waitsForDepotRoom(_:)`` (decision 497, P2-7).
    func runDepotEntryCandidates(of line: ServiceLine, memo: inout DispatchMemo) -> [Int] {
        guard !line.depots.isEmpty, line.hasRuns, clock.now.seconds >= 0 else { return [] }
        var stations: [StationID] = []
        for id in line.trains {
            guard let train = train(id: id), train.execution == nil, train.placement != nil, train.movement.rate > 0,
                  !isInDepot(train, of: line), let station = stationsStoppedAt(by: id).first, !stations.contains(station)
            else { continue }
            stations.append(station)
        }
        let horizon = clock.now.seconds + Self.runDepotLookahead
        var inTheWay: Set<TrainID>?
        var heldRuns: Set<TrainID>?
        var candidates: [Int] = []
        for station in stations {
            // Decision 535: on a ring, the trains facing each way round
            // against the runs going that way; a train one way keeps for
            // its runs (one facing the other way among them, turned round)
            // is not one too many the other way.
            var counted: [(RingDirection?, [Int], Int)] = []
            for way in runWays(of: line) {
                let waiting = runTrainsWaiting(of: line, at: station, way: way, paths: &memo.directions.paths)
                counted.append((way, waiting, pendingRunStarts(of: line, from: station, way: way, paths: &memo.directions.paths).count { $0 <= horizon }))
            }
            // Decision 954: an end of the line keeps the trains for its
            // first runs of the morning.
            let dawnKept = counted.first.flatMap { $0.1.first }.map { dawnRunsKept(of: line, at: station, for: trains[$0], memo: &memo) } ?? 0
            let kept = Set(counted.flatMap { $0.1.prefix($0.2) })
            for (way, waiting, wanted) in counted {
                // Decision 296: a train out of a depot for a run due here is
                // not one too many until that run leaves or is dropped.
                let due = isTrafficControlEnabled && pendingRunStarts(of: line, from: station, paths: &memo.directions.paths).contains { $0 - LineRun.earliestDispatch <= clock.now.seconds }
                let keep = max(wanted, dawnKept)
                var leaving = waiting.count > keep ? Array(waiting.suffix(waiting.count - keep).reversed()).filter { !kept.contains($0) } : []
                // Decision 609: under traffic control, off a ring, the last
                // waiting in ID order (the one its runs take last) is one too
                // many too when the runs leaving within the hour still each
                // find a train without it, of those waiting and those on
                // their way there (``runTrainsReady(of:at:way:)``). On the
                // Taoyuan Airport MRT a train late for its run at Airport
                // Terminal 2 had one sent out of the depot for it; arrived,
                // it stood there for hours on one of the station's three
                // tracks, as some run left within two hours all day.
                //
                // Decision 609, continued (KLRT-SPARE): so too on a ring, each
                // way round on its own (decision 535), with block sections
                // too, but not a train the other way keeps for its runs. On
                // the Kaohsiung light rail, as the morning's runs thinned out,
                // a train that ended its lap stood on its stop's one platform
                // that way, kept for a later run that a train still on its lap
                // would take, and that train, due on the same platform first,
                // waited behind it in a deadlock a minute each time (18 times
                // in the first morning under the realistic rules).
                //
                // Decision 1157 (FUKUOKA-NANAKUMA-LATE-40): with block sections
                // too at an end of the line with no track left for the next
                // train in (see ``endIsFull(_:of:)``) and a depot beside it
                // (``depotIsNear(_:of:)``), but not a train the end keeps
                // for the morning (decision 954). Not on a line with runs
                // that pass stations (decision 605, as decision 1156): at
                // the High Speed Rail's Nangang the trains standing on all
                // seven tracks wait for runs an hour or two off, so sent in
                // they came back late (THSR realistic 14 / 0 / +2 → 21 / 1
                // / +14, Nangang 07:55 34 minutes against 20).
                if isTrafficControlEnabled, leaving.isEmpty, let last = waiting.last,
                   Self.countsSurplus(on: line, at: station, way: way, blockSections: blockSections)
                    || (way == nil && waiting.count > dawnKept && !line.runs.contains { !$0.passes.isEmpty }
                        && endIsFull(station, of: line) && depotIsNear(trains[last], of: line, paths: &memo.directions.paths)),
                   !counted.contains(where: { $0.0 != way && $0.1.prefix($0.2).contains(last) }) {
                    let soon = pendingRunStarts(of: line, from: station, way: way, paths: &memo.directions.paths).filter { $0 <= clock.now.seconds + Self.runDepotSurplusLookahead }
                    var ready = runTrainsReady(of: line, at: station, way: way, paths: &memo.directions.paths)
                    if let one = ready.firstIndex(of: clock.now.seconds) { ready.remove(at: one) }
                    if Self.runsWithoutTrains(soon, ready: ready) == 0 { leaving = [last] }
                }
                // Decision 297: under traffic control, while no run from here
                // is due, a train in the way of a service waiting for its
                // route goes in too.
                // Decision 1199: skip `trainsInTheWay` when every waiting train
                // here is already in `leaving`.
                if isTrafficControlEnabled, !due, waiting.contains(where: { !leaving.contains($0) }) {
                    if inTheWay == nil { inTheWay = trainsInTheWay(memo: &memo.directions) }
                    // Decision 1125: but not, with block sections, the one
                    // the next run from here takes (the first waiting) when
                    // that run leaves before it could be back from a far
                    // depot and no train wants its track before then.
                    // Decision 1880: without block sections, not when that
                    // run leaves well before it could even be in the depot,
                    // no other train is there for it and its way out is
                    // free (``leavesBeforeIn(_:of:at:way:on:memo:)``).
                    let next = pendingRunStarts(of: line, from: station, way: way, paths: &memo.directions.paths).min()
                    leaving += waiting.enumerated().filter { place, index in
                        guard inTheWay!.contains(trains[index].id), !leaving.contains(index) else { return false }
                        guard place == 0, let next else { return true }
                        if blockSections {
                            return !leavesBeforeBack(trains[index], of: line, on: next, paths: &memo.directions.paths)
                                || trackWanted(of: trains[index], before: next, memo: &memo.directions)
                        }
                        return !leavesBeforeIn(trains[index], of: line, at: station, way: way, on: next, memo: &memo.directions)
                    }.map(\.element)
                }
                // Decision 609, continued: so too, though a run from here is
                // due, one whose own due run cannot leave now (it waits for
                // its route): it cannot take that run while it stands in the
                // way, and its run is left to another train, or to one out of
                // a depot (decision 296 does not keep it). Decision 556's
                // last way out sent such a train in only once the runs were
                // due to leave and made a deadlock (decision 570). Without
                // block sections only (see ``heldRunDepartures(memo:)``).
                var stuck: Set<Int> = []
                if isTrafficControlEnabled, !blockSections, due {
                    if inTheWay == nil { inTheWay = trainsInTheWay(memo: &memo.directions) }
                    if heldRuns == nil { heldRuns = Set(heldRunDepartures(memo: &memo.directions).map(\.train)) }
                    stuck = Set(waiting.filter { inTheWay!.contains(trains[$0].id) && heldRuns!.contains(trains[$0].id) && !leaving.contains($0) })
                    leaving += waiting.filter { stuck.contains($0) }
                }
                for index in leaving where !candidates.contains(index) {
                    if due, !stuck.contains(index), cameOutOfDepot(trains[index], to: station) { continue }
                    candidates.append(index)
                }
            }
        }
        return candidates
    }

    /// Decision 1125: the least ``lead(of:)``, in minutes, of the empty run
    /// into a depot for ``leavesBeforeBack(_:of:on:)`` to keep a train out
    /// of it: nearer than that, stepping into the depot and out again is
    /// quick, and a line's trains turning at a stop beside their depot
    /// each wait there for a run a few minutes off (the Kagoshima tram's
    /// at Takamibaba filled the stop and the line behind it).
    static let farDepotLead: Int64 = 8

    /// Decision 1157: whether the depot `train`, waiting without a service
    /// at a stop of `line`, reaches soonest is near: its empty run in has
    /// a lead (see ``lead(of:)``) under ``farDepotLead``.
    func depotIsNear(_ train: Train, of line: ServiceLine) -> Bool {
        var paths = PathMemo()
        return depotIsNear(train, of: line, paths: &paths)
    }

    func depotIsNear(_ train: Train, of line: ServiceLine, paths: inout PathMemo) -> Bool {
        guard let run = emptyRun(of: line, for: train, to: line.depots, paths: &paths)?.deadhead else { return false }
        return Self.lead(of: run) < Self.farDepotLead
    }

    /// Decision 1125: whether `train`, waiting without a service at a stop
    /// of `line`, would not be back there from the depot it reaches
    /// soonest by `start`, the first departure of the run it waits for: the
    /// depot is far (``farDepotLead``), and the empty run in and the run
    /// out again, each with its lead (see ``lead(of:)``), take longer than
    /// is left. Sent in for standing in a train's way (decision 297) it
    /// would leave its own run late: the Sanyo Shinkansen's trains through
    /// to Kumamoto, there 12 or 17 minutes between runs, went 10 km into
    /// Kumamoto's depot and came out again for each, 7 to 19 minutes late.
    func leavesBeforeBack(_ train: Train, of line: ServiceLine, on start: Int64) -> Bool {
        var paths = PathMemo()
        return leavesBeforeBack(train, of: line, on: start, paths: &paths)
    }

    func leavesBeforeBack(_ train: Train, of line: ServiceLine, on start: Int64, paths: inout PathMemo) -> Bool {
        guard let run = emptyRun(of: line, for: train, to: line.depots, paths: &paths)?.deadhead else { return false }
        let lead = Self.lead(of: run)
        return lead >= Self.farDepotLead && start - clock.now.seconds < 2 * lead * GameTime.secondsPerMinute
    }

    /// Decision 1880: whether `train`, the next one the runs of `line` from
    /// `station` take (the way round `way`, on a ring), is out of the way
    /// sooner on its own run, first leaving at `start`, than in the depot
    /// it reaches soonest: the depot is far (``farDepotLead``), the run
    /// leaves within half the time the empty run in takes (its
    /// ``lead(of:)``), no other train there or on its way is there for that
    /// run (``runTrainsReady(of:at:way:)``), and the run's way out is free
    /// now. The train it stands in the way of waits those few minutes; sent
    /// in, it would leave its own run without a train for at least three
    /// times as long.
    ///
    /// Without block sections only: with them ``leavesBeforeBack(_:of:on:)``
    /// answers instead.
    func leavesBeforeIn(_ train: Train, of line: ServiceLine, at station: StationID, way: RingDirection?, on start: Int64, memo: inout DirectionMemo) -> Bool {
        guard let run = emptyRun(of: line, for: train, to: line.depots, paths: &memo.paths)?.deadhead else { return false }
        let lead = Self.lead(of: run)
        guard lead >= Self.farDepotLead, 2 * (start - clock.now.seconds) <= lead * GameTime.secondsPerMinute else { return false }
        let starts = pendingRunStarts(of: line, from: station, way: way, paths: &memo.paths).filter { $0 <= start }
        var ready = runTrainsReady(of: line, at: station, way: way, paths: &memo.paths)
        if let one = ready.firstIndex(of: clock.now.seconds) { ready.remove(at: one) }
        guard Self.runsWithoutTrains(starts, ready: ready) > 0 else { return false }
        return runCouldLeaveNow(train, of: line, at: station, way: way, on: start, memo: &memo)
    }

    /// Decision 1880: whether `train`, waiting at `station`, could set off
    /// at once on the run of `line` from there first leaving at `start`:
    /// its route, or as much of it as it sets off on, is free.
    private func runCouldLeaveNow(_ train: Train, of line: ServiceLine, at station: StationID, way: RingDirection?, on start: Int64, memo: inout DirectionMemo) -> Bool {
        let today = GameTime.floorDivide(start, GameTime.secondsPerDay)
        for (index, run) in line.runs.enumerated() where line.stops[run.from] == station && (way == nil || run.way == way) && line.sends(run) {
            // A run may first leave after midnight of its service day.
            for day in (today - 2)...today where day >= 0 && run.runs(onDay: day) && (line.runDays[index] ?? -1) < day
                && run.fits(onDay: day) && run.start(onDay: day) == start {
                guard let trip = runTrip(of: line, run, for: train, memo: &memo),
                      let leaving = sentOut(train, on: trip.timetable(run, calling: line.stops, day: day, sentOutAt: clock.now), paths: &memo.paths),
                      case .granted = reservingDeparture(leaving, memo: &memo) else { continue }
                return true
            }
        }
        return false
    }

    /// Decision 1125: whether another train wants the track `train` stands
    /// on before `start`, `train`'s next run's first departure: a service
    /// on its way whose route ends on that track, or one waiting at a
    /// stop, due to leave before `start`, that waits for `train`. (On the
    /// Taoyuan Airport MRT a train kept at Airport Terminal 1 nine
    /// minutes for its run stood in the way of the trains due out of
    /// Airport Terminal 2 before it.)
    ///
    /// Decision 1911: of the services on their way, only one due there
    /// before `start`, as late as it runs now: one due after finds the
    /// track free. Of a line whose trains do not run far apart
    /// (``isSpreadOut(_:memo:)``) any counts, as before. Pingtung Line
    /// train 3266 lost its set so to a train for Fangliao due once 3266 had
    /// left: the set was sent the way to the depot at Chaozhou 11 minutes
    /// before it was to leave, and 3266 ran half an hour late.
    func trackWanted(of train: Train, before start: Int64, memo: inout DirectionMemo) -> Bool {
        let edges = Set(bodyStretches(of: train).map(\.traversal.edge))
        let anyTime = !isOnASpreadOutLine(train, memo: &memo)
        for other in trains where other.id != train.id {
            switch other.execution {
            case .travellingToStop(let stop, let cycle)?:
                guard let last = other.movement.edges.last, edges.contains(last) else { continue }
                let arrival = other.scheduledArrival(of: stop, cycle: cycle).seconds + max(0, lateness(of: other.id) ?? 0)
                if anyTime || arrival < start { return true }
            case .waitingAtStop(let stop, let cycle)?:
                guard other.timetable.indices.contains(stop), other.scheduledDeparture(of: stop, cycle: cycle).seconds < start,
                      let waited = awaitedRoute(of: other.id, memo: &memo) else { continue }
                if waited.holder == train.id { return true }
            case nil:
                continue
            }
        }
        return false
    }

    /// Decision 228: with traffic control off, a train of `line` waiting
    /// without a service at a station that another train is on its way to,
    /// to the platform it stands on, goes into the depot it reaches soonest
    /// when it would still stand there as that one arrives (see
    /// ``runLeaving(of:at:readyAt:)``): it makes way for it, and comes out
    /// again in time for its run. The first such train in ID order.
    private func makingWay(of line: ServiceLine, memo: inout DirectionMemo) -> (index: Int, trip: LineTrip)? {
        guard !isTrafficControlEnabled else { return nil }
        let now = clock.now.seconds
        // Where the trains on their way to a call stop, and when the first
        // of them arrives there.
        var bound: [TrackEdgeID: (station: StationID, arrival: Int64)] = [:]
        for other in trains {
            guard case .travellingToStop(let stop, let cycle)? = other.execution else { continue }
            var last = other.movement.edges.last
            if last == nil, case .onEdge(let traversal, _)? = other.position { last = traversal.edge }
            guard let last else { continue }
            let at = other.scheduledArrival(of: stop, cycle: cycle).seconds
            if at < bound[last]?.arrival ?? .max { bound[last] = (other.timetable[stop].station, at) }
        }
        guard !bound.isEmpty else { return nil }
        for id in line.trains {
            guard let index = trains.firstIndex(where: { $0.id == id }) else { continue }
            let train = trains[index]
            guard train.execution == nil, train.placement != nil, train.movement.rate > 0 else { continue }
            let edges = Set(bodyStretches(of: train).map(\.traversal.edge))
            guard let station = stationsStoppedAt(by: id).first, self.station(id: station)?.isDepot == false, !isInDepot(train, of: line),
                  let arrival = edges.compactMap({ edge in bound[edge].flatMap { $0.station == station ? $0.arrival : nil } }).min(),
                  (runLeaving(of: train, at: station, readyAt: now) ?? .max) > arrival - Self.platformClearance,
                  var trip = emptyRun(of: line, for: train, to: line.depots, paths: &memo.paths) else { continue }
            // Decision 547: only with a siding for it (decision 280);
            // decision 2576: or the next depot with room when the nearest is full.
            if let depot = trip.deadhead?.to, !depotHasRoom(depot, for: train, paths: &memo.paths) {
                guard let other = otherDepotRun(of: line, for: train, besides: depot, memo: &memo) else { continue }
                trip = other
            }
            return (index, trip)
        }
        return nil
    }

    // MARK: - Out of the depot

    /// The empty run to `station` of the train that leaves first of those
    /// of `line` standing in its depots: the first in ID order of the
    /// depot whose first has the shortest run (then the depot listed
    /// first), with its index. Kept in `memo` for where the train stands.
    /// Decision 1725: the first, that is, that no other train boxes in on
    /// its siding (``isBoxedIn(_:at:turned:)``).
    /// With `way` (decision 535) for a run going that way round a ring.
    ///
    /// Decision 1994: of a depot whose trains all stand inside it
    /// (``standsInside(_:depot:paths:)``), the way of the first by the
    /// headshunt it comes forward to (``pullOutFromInside(of:for:in:to:way:paths:)``):
    /// such a depot is as far as that, and it is not sent a train for from
    /// one further away.
    func runPullOut(of line: ServiceLine, to station: StationID, way: RingDirection? = nil, memo: inout DispatchMemo) -> (index: Int, trip: LineTrip)? {
        var best: (index: Int, trip: LineTrip, seconds: Int64)?
        for depot in line.depots {
            var first: (index: Int, trip: LineTrip?)?
            // Decision 1994: the first that has to come forward inside the
            // depot before it leaves, for a depot with no other.
            var inside: Int?
            for id in trainsByWayOut(of: line, from: depot, paths: &memo.directions.paths) {
                guard let index = trainIndexFast(of: id) else { continue }
                let train = trains[index]
                guard train.execution == nil, train.movement.rate > 0, isStopped(train, at: depot), let placement = train.placement else { continue }
                if standsInside(train, depot: depot, paths: &memo.directions.paths) {
                    if inside == nil { inside = index }
                    continue
                }
                var trip: LineTrip?
                // Decision 1398: on a line with lanes, kept by the lane of
                // the run it would be sent for too, which names the platforms
                // its way ends at (``emptyRun(of:for:to:facing:paths:)``).
                let lane = emptyRunLane(of: train, on: line, to: station, memo: &memo.directions.paths)
                let query = RunDepotQuery(train: train.id, from: placement, to: station, way: way, lane: lane)
                if let known = memo.runDepotTrips[query] {
                    trip = known
                } else {
                    trip = emptyRun(of: line, for: train, to: [station], facing: way, paths: &memo.directions.paths)
                    memo.runDepotTrips[query] = .some(trip)
                }
                // Decision 1725: one boxed in on its siding the way it
                // would set off leaves the other way where that is clear,
                // and is passed over for the next in ID order where it is
                // not (last in, first out). Not kept in `memo`: who stands
                // in its way changes as trains move.
                if let leaving = trip, isBoxedIn(train, at: depot, turned: leaving.turnsFirst) {
                    guard !isBoxedIn(train, at: depot, turned: !leaving.turnsFirst),
                          let other = emptyRun(of: line, for: train, to: [station], facing: way, turning: !leaving.turnsFirst, paths: &memo.directions.paths)
                    else { continue }
                    trip = other
                }
                first = (index, trip)
                break
            }
            if first == nil, let inside {
                first = (inside, pullOutFromInside(of: line, for: trains[inside], in: depot, to: station, way: way, paths: &memo.directions.paths))
            }
            guard let index = first?.index, let trip = first?.trip, let run = trip.deadhead, best.map({ run.seconds + run.onward < $0.seconds }) ?? true else { continue }
            best = (index, trip, run.seconds + run.onward)
        }
        return best.map { ($0.index, $0.trip) }
    }

    /// The train of `line`, a line with runs and depots, to send out of a
    /// depot now, with its empty run, or `nil` (decision 221). For each
    /// stop in turn: when some run due by the time a train out of the
    /// depot would stand there finds no train there by its first departure
    /// (of those waiting there, and those on their way that arrive by
    /// then, see ``runsWithoutTrains(_:ready:)``), the train out of the
    /// nearest depot (see ``runPullOut(of:to:memo:)``). A run is due by
    /// then when its first departure, less ``LineRun/earliestDispatch`` and
    /// the run out's lead (decision 209's: the least dwell and the run's
    /// seconds, in whole minutes, and a minute more), has come. Under
    /// traffic control the stop must have a berth for the train (see
    /// ``endHasRoom(_:for:)``, decision 290), the train must be able to
    /// take its route now, and only the runs it can stand at before their
    /// last moment to leave count (decision 296); a train on its way
    /// expected there by the time this one would stand there takes a run
    /// whenever it leaves (decision 302).
    func runTrainLeavingDepot(of line: ServiceLine, memo: inout DispatchMemo) -> (index: Int, trip: LineTrip)? {
        guard !line.depots.isEmpty, line.hasRuns, clock.now.seconds >= 0 else { return nil }
        let now = clock.now.seconds
        var seen: Set<StationID> = []
        for station in line.stops where seen.insert(station).inserted {
            // Decision 535: on a ring, each way round on its own.
            for way in runWays(of: line) {
                let starts = pendingRunStarts(of: line, from: station, way: way, paths: &memo.directions.paths)
                // Nothing is due within the look ahead: no run out takes longer.
                let soon = starts.filter { $0 - LineRun.earliestDispatch - Self.runDepotLookahead <= now }
                // Decision 1199 (TICK-PERF): `runsWithoutTrains([], ready:)` is
                // always 0, so skip scanning every train at stations with no
                // run due within the look ahead.
                guard !soon.isEmpty else { continue }
                let ready = runTrainsReady(of: line, at: station, way: way, paths: &memo.directions.paths)
                // Decision 1701: where no train in a depot has a way there,
                // one that turns back on its way, or has.
                guard Self.runsWithoutTrains(soon, ready: ready) > 0,
                      let (index, trip) = runPullOut(of: line, to: station, way: way, memo: &memo)
                        ?? (way == nil ? turnBackPullOut(of: line, to: station, soon: soon, ready: ready, memo: &memo) : nil),
                      // Decision 1994: one inside a depot comes forward in
                      // its own time (``trainComingForward(of:memo:)``).
                      let run = trip.deadhead, run.from != run.to
                else { continue }
                let lead = Self.lead(of: run) * GameTime.secondsPerMinute
                // Decision 296: under traffic control, only the runs it can
                // stand at in time for: a run out that arrives after a run's
                // last moment to leave does not take it.
                let reachable = soon.filter { !isTrafficControlEnabled || $0 + LineRun.latestDispatch >= now + lead }
                // Decision 302: under traffic control, a train on its way that
                // stands there by the time this one would takes any run: a
                // late train beats a run out that arrives after it. One already
                // behind its arrival there counts as there now, as before: how
                // far it still has to go is not known.
                let covering = isTrafficControlEnabled ? ready.map { $0 > now && $0 <= now + lead ? Int64.min : $0 }.sorted() : ready
                let due = reachable.filter { $0 - LineRun.earliestDispatch - lead <= now }
                guard Self.runsWithoutTrains(due, ready: covering) > 0 else { continue }
                // Decision 290: under traffic control, only with a berth there
                // for it; without one it stays in the depot.
                if isTrafficControlEnabled, !endHasRoom(station, for: trains[index], memo: &memo.directions.paths) { continue }
                if isTrafficControlEnabled, let leaving = firstDeparture(of: trains[index], on: trip, calling: line.stops),
                   case .held(let holder) = reservingDeparture(leaving, memo: &memo.directions) {
                    // Decision 1821: on a short line without block sections,
                    // held on its way to the nearest berth of an end of the
                    // line it would reach after its run is due to leave if it
                    // waited (``clearing(_:at:of:)``), while no run of the
                    // line comes in there, the way out is asked again to a
                    // free berth, as the empty run it is sent as goes
                    // (``pullOutBerths(of:leaving:to:memo:)``).
                    // Only the berth changes; see
                    // ``depotFeedsAlone(_:of:until:)``. On the mid and long
                    // lines it was tried on, the trains sent so at dawn left
                    // more of the day's runs without one (``DispatchTier``).
                    guard !blockSections, !trains[index].isDeadheading, station == line.stops.first || station == line.stops.last,
                          let uncovered = Self.firstRunWithoutTrain(due, ready: covering),
                          uncovered - lead < clearing(holder, at: station, of: line),
                          dispatchTier(of: line, memo: &memo.directions.paths) == .short,
                          depotFeedsAlone(station, of: line, until: now + lead + LineRun.earliestDispatch)
                    else { continue }
                    var asked = trains[index]
                    asked.isDeadheading = true
                    guard var empty = firstDeparture(of: asked, on: trip, calling: line.stops) else { continue }
                    empty.isDeadheading = leaving.isDeadheading
                    if case .held = reservingDeparture(empty, memo: &memo.directions) { continue }
                }
                return (index, trip)
            }
        }
        return nil
    }

    /// Decision 1821: the soonest a train of `line` out of a depot, kept
    /// from its way to `station` by `holder`, could be let go: when `holder`
    /// arrives there, as late as it runs, if it is itself an empty train of
    /// the line on its way to end there; now, for any other, of which
    /// nothing is known.
    ///
    /// Asked only whether a train was too late already, a depot let each go
    /// just as it became late: at Hineno's the trains out were spaced so all
    /// morning, and on the platforms' real lengths (decision 1781) a hole
    /// of 55 minutes opened at Tennoji at 09:25. A depot that sees the
    /// train ahead will be 31 minutes on the way sends the next at once.
    private func clearing(_ holder: TrainID, at station: StationID, of line: ServiceLine) -> Int64 {
        let now = clock.now.seconds
        guard line.trains.contains(holder), let ahead = train(id: holder), ahead.isDeadheading, ahead.execution != nil,
              let last = ahead.timetable.last, last.station == station
        else { return now }
        let (arrival, overflow) = last.arrival.seconds.addingReportingOverflow(max(Int64(0), lateness(of: holder) ?? 0))
        return overflow ? .max : max(now, arrival)
    }

    /// Decision 1821: whether `station`, a stop of `line`, is fed by its
    /// depots alone until `until`: no run of the line comes in to it from
    /// now until then, by the timetable, nor a train of the line in service
    /// on its way to end there, as late as it runs.
    ///
    /// A train out of a depot is asked its way out to the stop's nearest
    /// berth, while it is sent to a free one (decision 290). The nearest
    /// may hold a train standing there overnight, or be the one the last
    /// train out is bound for, which it may not follow onto (see
    /// ``isLeading(_:onto:for:memo:)``); the way round to another berth is only
    /// taken whole (decision 57), and the last train out, still on its way
    /// along the line, held that. On the Hanwa Line under the simple rules
    /// (traffic control on, block sections off) each train out of Hineno's
    /// depot so waited for the one before to arrive, 18 minutes to Wakayama
    /// and 31 to Tennoji, with 16 trains in the depot and runs from 05:00
    /// not sent, though no train came in to either end before 06:31. Without
    /// block sections, where the train would come late for its run waiting,
    /// at an end only the depots feed, ``runTrainLeavingDepot(of:memo:)``
    /// asks it again to a free berth. Asked so at every stop and at any time,
    /// the trains out took the berths the trains coming in needed: Hong
    /// Kong's South Island Line under the simple rules went from 68 runs
    /// late to 105.
    func depotFeedsAlone(_ station: StationID, of line: ServiceLine, until: Int64) -> Bool {
        let now = clock.now.seconds
        for id in line.trains {
            guard let train = train(id: id), train.execution != nil, !train.isDeadheading,
                  let last = train.timetable.last, last.station == station
            else { continue }
            // As late as it runs now: one behind its time there is still
            // to come in.
            let late = max(Int64(0), lateness(of: id) ?? 0)
            let (arrival, overflow) = last.arrival.seconds.addingReportingOverflow(late)
            if !overflow, arrival <= until { return false }
        }
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        for run in line.runs where line.stops[run.to] == station && line.sends(run) {
            guard let arrival = run.times.last?.arrival else { continue }
            for day in (today - 1)...(today + 1) where day >= 0 && run.runs(onDay: day) && run.fits(onDay: day) {
                let at = day * GameTime.secondsPerDay + arrival
                if at >= now, at <= until { return false }
            }
        }
        return true
    }

    /// Decision 297: the trains without a service holding track that a
    /// service waiting for its route needs (see ``awaitedRoute(of:memo:)``).
    /// In the high-speed demo a set that ended its run at Taichung stood an
    /// hour on the loop every southbound set calls at, its way out north
    /// held by the sets queued for that loop; a set waiting at a terminus
    /// keeps the sets arriving from a platform the same way.
    ///
    /// Decision 609, continued: or that another train without a service
    /// needs for a due run it cannot leave on (see
    /// ``heldRunDepartures(memo:)``). On the Taoyuan Airport MRT under the
    /// simple rules with traffic control, a train that had ended its run at
    /// Airport Terminal 2 stood on the platform the due run of one at
    /// Terminal 1 was bound for, and that one on the platform the first
    /// one's was: neither was a service, so neither was in the way.
    func trainsInTheWay(memo: inout DirectionMemo) -> Set<TrainID> {
        // Decision 878 (TICK-REAL): as last worked out, for the world as
        // it was then (see ``WorldAnswers``).
        if answersHold(memo), let known = memo.answers.inTheWay {
            if let audit = Self.answerAudit {
                audit.checked += 1
                precondition(known == workedOutTrainsInTheWay(memo: &memo), "the trains in the way kept are not those worked out again")
            }
            return known
        }
        let worked = workedOutTrainsInTheWay(memo: &memo)
        settleAnswers(&memo)
        memo.answers.inTheWay = worked
        return worked
    }

    /// ``trainsInTheWay(memo:)``, worked out.
    /// Decision 1199 (TICK-PERF): computes one `trafficPlan` for the pass,
    /// keeps active trains' awaited routes as `TrackCover`s instead of
    /// materializing thousands of spans into sets, and reuses cached
    /// `heldTrack`s for idle trains.
    private func workedOutTrainsInTheWay(memo: inout DirectionMemo) -> Set<TrainID> {
        let idle = trains.filter { $0.execution == nil && $0.position != nil }
        guard !idle.isEmpty else { return [] }
        let plan = trafficPlan(memo: &memo)
        var coverWays: [(train: TrainID, cover: TrackCover)] = []
        for train in trains where train.execution != nil {
            if let cover = awaitedRouteCover(of: train, plan: plan, memo: &memo) {
                coverWays.append((train.id, cover))
            }
        }
        let heldWays = heldRunDepartures(memo: &memo)
        guard !coverWays.isEmpty || !heldWays.isEmpty else { return [] }
        var result: Set<TrainID> = []
        for train in idle {
            let own = heldTrack(train, memo: &memo)
            let foulsCover = coverWays.contains { way in
                way.train != train.id
                    && (network.fouls(own.body, way.cover.contains)
                        || (!own.reservation.isEmpty && network.fouls(own.reservation, way.cover.contains)))
            }
            if foulsCover {
                result.insert(train.id)
                continue
            }
            let foulsHeld = heldWays.contains { way in
                way.train != train.id
                    && (network.fouls(own.body, way.needs)
                        || (!own.reservation.isEmpty && network.fouls(own.reservation, way.needs.contains)))
            }
            if foulsHeld { result.insert(train.id) }
        }
        return result
    }

    /// Decision 609, continued: under traffic control, the trains without
    /// a service, of lines with runs, whose due run (decision 133) the
    /// dispatcher cannot send out now (see ``readyRunTrain(of:_:day:)``):
    /// its route is held, and so is the route its line names for the leg
    /// (decision 570). Each with the track its route needs, in ID order.
    /// Not with block sections: there a route is held only up to the next
    /// signal and clears as the train ahead moves on, and sending such
    /// trains in left the Wenhu line's runs later under the realistic rules.
    ///
    /// Decision 1163: but with block sections a long leg's departure
    /// (decision 294), which must find its leg free or trains to follow on
    /// as far as its stop's approach (``approachEnd(of:_:)``) to set off,
    /// with that much of its route: a train without a service standing on
    /// it never moves on. On the Kyushu Shinkansen the last train of the
    /// night to Sendai stood on Sendai's platform till its run of the
    /// morning (the sidings full), on the way of the first train out of
    /// Kagoshima-Chuo, which runs to Kumamoto without a call: that one
    /// waited five minutes past its time, in a deadlock, for the
    /// dispatcher's last resort to put it on its run
    /// (``runTrainPutOnItsRun(in:memo:)``), and only then was the train at
    /// Sendai in a service's way and sent into the sidings.
    func heldRunDepartures(memo: inout DirectionMemo) -> [(train: TrainID, needs: Set<TrackResource>)] {
        guard isTrafficControlEnabled else { return [] }
        // Decision 878 (TICK-REAL): as last worked out, for the world as
        // it was then (see ``WorldAnswers``).
        if answersHold(memo), let known = memo.answers.heldRuns {
            if let audit = Self.answerAudit {
                audit.checked += 1
                let again = workedOutHeldRunDepartures(memo: &memo)
                precondition(again.count == known.count && zip(again, known).allSatisfy { $0.train == $1.train && $0.needs == $1.needs },
                             "the due runs that cannot leave kept are not those worked out again")
            }
            return known
        }
        let worked = workedOutHeldRunDepartures(memo: &memo)
        settleAnswers(&memo)
        memo.answers.heldRuns = worked
        return worked
    }

    /// ``heldRunDepartures(memo:)``, worked out.
    private func workedOutHeldRunDepartures(memo: inout DirectionMemo) -> [(train: TrainID, needs: Set<TrackResource>)] {
        var held: [(train: TrainID, needs: Set<TrackResource>)] = []
        for train in trains where train.execution == nil && train.position != nil {
            guard let line = lines.first(where: { $0.hasRuns && $0.trains.contains(train.id) }),
                  let departing = dueRunDeparture(of: train, on: line, memo: &memo)
            else { continue }
            // Decision 1163 / 1199: with block sections, only a long leg
            // (> `approachReach`) with an `approachEnd` qualifies — check that
            // before paying for `reservingDeparture`.
            var approach: Set<TrackResource>?
            if blockSections {
                let route = routeStretches(of: departing)
                guard route.moves else { continue }
                var total: Int64 = 0
                for stretch in route.stretches {
                    let (sum, overflow) = total.addingReportingOverflow(stretch.to - stretch.from)
                    total = overflow ? .max : sum
                }
                guard total < .max, total > Self.approachReach else { continue }
                let envelopes = authorityEnvelopes(of: departing, along: route.stretches)
                guard let end = approachEnd(of: departing, envelopes) else { continue }
                guard case .held = reservingDeparture(departing, memo: &memo) else { continue }
                approach = authorityEnvelope(envelopes, to: end)
            } else {
                guard case .held = reservingDeparture(departing, memo: &memo) else { continue }
            }
            if let preferred = dueRunPreferredDeparture(of: train, on: line, memo: &memo),
               case .granted = reserving(preferred, following: blockSections, memo: &memo) {
                continue
            }
            held.append((train.id, approach ?? routeEnvelope(of: departing).resources))
        }
        return held
    }

    /// Decision 556, continued (TYMCLIST9): the empty run of `train`
    /// into the depot of `line` it reaches soonest of those other than
    /// `full` with a siding for it, when, under traffic control, it is in
    /// the way of a service waiting for its route (see
    /// ``trainsInTheWay(memo:)``); `nil` otherwise.
    /// Decision 2576: with traffic control off, where ``trainsInTheWay(memo:)``
    /// has no waiting routes to check, any such train whose nearest depot
    /// is full goes to the depot it reaches soonest of those with a siding
    /// for it.
    func otherDepotRun(of line: ServiceLine, for train: Train, besides full: StationID, memo: inout DirectionMemo) -> LineTrip? {
        guard line.hasRuns else { return nil }
        let others = line.depots.filter { $0 != full && depotHasRoom($0, for: train, paths: &memo.paths) }
        guard !others.isEmpty else { return nil }
        if isTrafficControlEnabled, !trainsInTheWay(memo: &memo).contains(train.id) { return nil }
        return emptyRun(of: line, for: train, to: others, paths: &memo.paths)
    }

    /// Decision 808: the first train its line would send into a depot now
    /// (see ``runDepotEntryCandidates(of:memo:)``) but for the depot it
    /// reaches soonest having no siding for it, in no service's way
    /// itself, that holds track of the empty run a train in the way would
    /// make into a depot (see ``holdsDepotRun(_:ofAny:memo:)``), with the
    /// empty run into the depot it reaches soonest of those with a siding
    /// for it, whose way it can take now; or `nil`. A last resort of the
    /// deadlock's ways out: decision 556's continuation (TYMCLIST9) sends
    /// only a train in a service's way to the farther depot. On the
    /// Taoyuan Airport MRT as it was bought before decision 605, under
    /// the realistic rules, the last service of the night waited at
    /// Kengkou until morning for a berth of Airport Terminal 1: the train
    /// on it was in the way and bound for Qingpu, Luzhu being full, by
    /// the berth of Terminal 2 where another stood between runs, in no
    /// service's way itself and so waiting for Luzhu.
    func depotRunClearing(memo: inout DispatchMemo) -> (index: Int, line: ServiceLine, trip: LineTrip)? {
        guard isTrafficControlEnabled else { return nil }
        var inTheWay: Set<TrainID>?
        for line in lines where line.hasRuns && line.depots.count > 1 {
            for index in runDepotEntryCandidates(of: line, memo: &memo) {
                let train = trains[index]
                guard let nearest = emptyRun(of: line, for: train, to: line.depots, paths: &memo.directions.paths)?.deadhead?.to, !depotHasRoom(nearest, for: train, paths: &memo.directions.paths) else { continue }
                let others = line.depots.filter { $0 != nearest && depotHasRoom($0, for: train, paths: &memo.directions.paths) }
                guard !others.isEmpty else { continue }
                if inTheWay == nil { inTheWay = trainsInTheWay(memo: &memo.directions) }
                guard !inTheWay!.contains(train.id), holdsDepotRun(train, ofAny: inTheWay!, memo: &memo.directions),
                      let trip = emptyRun(of: line, for: train, to: others, paths: &memo.directions.paths),
                      let leaving = firstDeparture(of: train, on: trip, calling: line.stops),
                      case .granted = reservingDeparture(leaving, memo: &memo.directions)
                else { continue }
                return (index, line, trip)
            }
        }
        return nil
    }

    /// Decision 808: whether `train`, without a service, holds track of
    /// the empty run one of `inTheWay` (see ``trainsInTheWay(memo:)``)
    /// would make now into a depot of its line with a siding for it, a
    /// run whose route is held.
    private func holdsDepotRun(_ train: Train, ofAny inTheWay: Set<TrainID>, memo: inout DirectionMemo) -> Bool {
        guard !inTheWay.isEmpty else { return false }
        let own = held(train)
        for other in trains where other.id != train.id && inTheWay.contains(other.id) {
            guard let line = lines.first(where: { $0.hasRuns && !$0.depots.isEmpty && $0.trains.contains(other.id) }),
                  !isInDepot(other, of: line)
            else { continue }
            let depots = line.depots.filter { depotHasRoom($0, for: other, paths: &memo.paths) }
            guard !depots.isEmpty, let trip = emptyRun(of: line, for: other, to: depots),
                  let leaving = firstDeparture(of: other, on: trip, calling: line.stops),
                  case .held = reservingDeparture(leaving, memo: &memo),
                  network.fouls(own, routeEnvelope(of: leaving).resources)
            else { continue }
            return true
        }
        return false
    }

    /// Decision 296: whether `train`, standing without a service at
    /// `station`, last ran there empty out of a depot (its timetable, kept
    /// once the run ends, starts at a depot and ends there).
    func cameOutOfDepot(_ train: Train, to station: StationID) -> Bool {
        guard let first = train.timetable.first, let last = train.timetable.last, last.station == station else { return false }
        return self.station(id: first.station)?.isDepot == true
    }

    // MARK: - Room at the end

    /// Decision 290: the berths of `station` that `train` fits and that
    /// are free for it: no part of another train stands on their track,
    /// and no train on its way to the station is bound for it (its route
    /// ends there).
    ///
    /// Decision 1286: of its line's own berths there, where an empty run
    /// of the line keeps to them (``ownBerths(of:at:memo:)``).
    func freeEndBerths(_ station: StationID, for train: Train, memo: inout PathMemo) -> [Berth] {
        var taken: Set<TrackEdgeID> = []
        for other in trains where other.id != train.id {
            for stretch in bodyStretches(of: other) { taken.insert(stretch.traversal.edge) }
            if case .travellingToStop(let call, _)? = other.execution, other.timetable[call].station == station,
               let last = other.movement.edges.last {
                taken.insert(last)
            }
        }
        let own = ownBerths(of: train, at: station, memo: &memo)
        return berths(of: station, length: train.length).filter { !taken.contains($0.traversal.edge) && own?.contains($0) != false }
    }

    /// Decision 1157: whether `station`, an end of `line`, off a ring and
    /// with block sections, has no track left for the train after the one
    /// now on its way in: a train on its way there is bound for one of its
    /// platform tracks, and on each of the others a train stands (or one
    /// is bound for it too). There an end counts a waiting train one too
    /// many by the hour's runs as the stops between the ends do (decision
    /// 609), before the next train in waits outside for a platform. With
    /// no train on its way in, the end's trains wait as before.
    ///
    /// On Fukuoka's Nanakuma Line under the realistic rules, as the
    /// morning peak ended four trains with no run to take stood an hour on
    /// four of Hashimoto's five tracks, the depot just past them, and the
    /// line turned round on the fifth: each train in waited a station or
    /// two back for it, ending its trip more than five minutes late, and
    /// the train decision 297 then sent in was the one just come in.
    ///
    /// Only where the depot is beside the end (``depotIsNear(_:of:)``):
    /// on the Taoyuan Airport MRT, whose ends are a quarter of an hour
    /// and more from its depots, the same rule without it sent trains
    /// off that the end's next runs then waited for (141 → 143 trips
    /// late a day).
    func endIsFull(_ station: StationID, of line: ServiceLine) -> Bool {
        guard blockSections, !line.isRing, station == line.stops.first || station == line.stops.last else { return false }
        let tracks = Set(network.platforms(of: station).map(\.edge))
        guard !tracks.isEmpty else { return false }
        var taken: Set<TrackEdgeID> = []
        var bound = false
        for other in trains {
            for stretch in bodyStretches(of: other) { taken.insert(stretch.traversal.edge) }
            if case .travellingToStop(let call, _)? = other.execution, other.timetable[call].station == station,
               let last = other.movement.edges.last, tracks.contains(last) {
                taken.insert(last)
                bound = true
            }
        }
        return bound && tracks.allSatisfy(taken.contains)
    }

    /// Decision 290: whether `station` has a berth for `train`, about to
    /// be sent out of a depot to it, beyond those the trains already sent
    /// out of a depot to it and not yet on their way will take: more of
    /// its tracks have a free berth (see ``freeEndBerths(_:for:)``) than
    /// there are such trains. Asked under traffic control: a set sent out
    /// to a terminus with every track taken stood on the depot's single
    /// lead waiting for one, and the sets there could not go in past it.
    ///
    /// Decision 1286: where `train`'s line keeps its empty runs to its own
    /// berths there, the room is theirs, and a train sent out to berths
    /// that are none of them takes none of it.
    func endHasRoom(_ station: StationID, for train: Train, memo: inout PathMemo) -> Bool {
        let free = Set(freeEndBerths(station, for: train, memo: &memo).map(\.traversal.edge))
        let own = ownBerths(of: train, at: station, memo: &memo)
        var coming = 0
        for other in trains {
            guard other.id != train.id, other.isDeadheading, case .waitingAtStop(0, _)? = other.execution,
                  other.timetable.count > 1, other.timetable.last?.station == station,
                  self.station(id: other.timetable[0].station)?.isDepot == true
            else { continue }
            // Decision 1398: asked as ``endsWithRoom(of:besides:for:memo:)``
            // asks it.
            if keepsClear(other, of: own, at: station, memo: &memo) { continue }
            coming += 1
        }
        return free.count > coming
    }

    /// Decision 290: the free berths (see ``freeEndBerths(_:for:)``) a
    /// train of a line with runs, sent out of a depot under traffic control
    /// and leaving it from stop `stop`, runs to at `call`; `nil` for any
    /// other departure, or when none is free (it then takes the nearest,
    /// as before).
    ///
    /// Decision 816: so too a train run empty between the stops of a line
    /// with runs and no depot (see ``runTrainToAnotherEnd(in:memo:)``).
    func pullOutBerths(of train: Train, leaving stop: Int, to call: StationID, memo: inout PathMemo) -> Set<Berth>? {
        guard isTrafficControlEnabled, train.isDeadheading, station(id: call)?.isDepot == false, followsRealTimetable(train),
              station(id: train.timetable[stop].station)?.isDepot == true
                || lines.contains(where: { $0.hasRuns && $0.depots.isEmpty && $0.trains.contains(train.id) })
        else { return nil }
        let free = freeEndBerths(call, for: train, memo: &memo)
        return free.isEmpty ? nil : Set(free)
    }

    /// Decision 1071: the free berths of an intermediate stop `call` that lie
    /// on the platforms the line's route preferences use for the direction of
    /// the next pending run leaving `call` that `train` (leaving a depot) is
    /// for, so a pull-out waits on its own direction's platform instead of
    /// blocking through trains the other way. `nil` at a line's ends, on a
    /// ring, or when no such free berth exists.
    ///
    /// Decision 1071, continued: only the berths it would stand at facing
    /// that run's way (the run's next stop ahead of it, nearer than the stop
    /// behind). One arriving the other way would reach the others only by
    /// running against the traffic on that direction's track, to turn round
    /// there: on Kumamoto's trams A15, sent out late for a run from
    /// Shin-Suizenji-ekimae, did, got ahead of A1 and stood six minutes at
    /// Karashima-cho with A1 behind it, both held. Without such a berth it
    /// takes the nearest free one (decision 290). Nor at a stop another
    /// line with runs calls at: its trains stand at those platforms too, and
    /// a pull-out kept to its run's side left them none. The Sanyo
    /// Shinkansen's trains through to Kumamoto, standing there between
    /// runs, with the Kyushu Shinkansen's pull-outs out of Kumamoto's yard
    /// on that side, left the trains southbound held outside Kumamoto
    /// for twenty minutes of the day.
    func intermediatePullOutBerths(of train: Train, leaving stop: Int, to call: StationID, memo: inout PathMemo) -> Set<Berth>? {
        guard isTrafficControlEnabled, blockSections, train.isDeadheading, station(id: train.timetable[stop].station)?.isDepot == true,
              station(id: call)?.isDepot == false,
              let line = lines.first(where: { $0.hasRuns && !$0.isRing && $0.trains.contains(train.id) }),
              let stopIndex = line.stops.firstIndex(of: call), stopIndex > 0, stopIndex < line.stops.count - 1,
              !lines.contains(where: { $0.id != line.id && $0.hasRuns && $0.stops.contains(call) })
        else { return nil }
        let now = clock.now.seconds
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        // Decision 1306: the runs that leave the stop from the index of
        // the line's runs, in the runs' order as before: the sort below
        // is by start alone, so two runs starting together stay in the
        // order they were come by.
        var pending: [(start: Int64, outbound: Bool)] = []
        let runIndex = memo.runIndex(of: line)
        for index in line.runs(leaving: stopIndex, index: runIndex) where line.sends(line.runs[index]) {
            let run = line.runs[index]
            for day in (today - 2)...(today + 1) where day >= 0 && run.runs(onDay: day) && (line.runDays[index] ?? -1) < day
                && LineRun.fits(lastSecond: runIndex.lastSeconds[index], onDay: day) {
                let start = run.start(onDay: day)
                if start + LineRun.latestDispatch >= now { pending.append((start, run.isOutbound)) }
            }
        }
        if let audit = Self.answerAudit {
            audit.pendingStartsFromTheIndex += 1
            var scanned: [(start: Int64, outbound: Bool)] = []
            for (index, run) in line.runs.enumerated() where run.from == stopIndex && line.sends(run) {
                for day in (today - 2)...(today + 1) where day >= 0 && run.runs(onDay: day) && (line.runDays[index] ?? -1) < day && run.fits(onDay: day) {
                    let start = run.start(onDay: day)
                    if start + LineRun.latestDispatch >= now { scanned.append((start, run.isOutbound)) }
                }
            }
            precondition(pending.count == scanned.count && zip(pending, scanned).allSatisfy { $0.start == $1.start && $0.outbound == $1.outbound },
                         "the runs still to leave a stop found from the index are not those found going through every run")
        }
        pending.sort { $0.start < $1.start }
        let already = runTrainsWaiting(of: line, at: call, paths: &memo).count
        guard pending.indices.contains(already) else { return nil }
        let outbound = pending[already].outbound
        var edges: Set<TrackEdgeID> = []
        // Decision 1398 (decision 1304, §6 point 3): on a line with lanes,
        // only the preferences a run of the lane it is for takes; they
        // were every lane's. With no lane, every preference, as before.
        let lane = emptyRunLane(of: train, on: line, to: call, memo: &memo)
        let routes = lane.map { Self.preferences(line.routePreferences, of: line, takenBy: $0) } ?? line.routePreferences
        for pref in routes where pref.to == stopIndex && (pref.from < stopIndex) == outbound {
            edges.insert(pref.platform.edge)
            for alt in pref.alternates { edges.insert(alt.edge) }
        }
        guard !edges.isEmpty else { return nil }
        let ahead = line.stops[outbound ? stopIndex + 1 : stopIndex - 1], behind = line.stops[outbound ? stopIndex - 1 : stopIndex + 1]
        let free = freeEndBerths(call, for: train, memo: &memo).filter { berth in
            guard edges.contains(berth.traversal.edge) else { return false }
            let at = TrainPosition.onEdge(berth.traversal, offset: berth.offset)
            guard let there = path(from: at, toStation: ahead, length: train.length) else { return false }
            guard let back = path(from: at, toStation: behind, length: train.length) else { return true }
            return there.distance < back.distance
        }
        return free.isEmpty ? nil : Set(free)
    }

    /// Decision 1071, continued: whether `candidate`, out of a depot to
    /// stand at its last call for a run of its line, leaves there on that
    /// run ten minutes or more before `other`, on its way to that stop, is
    /// due there (late as it is). Such a pull-out stands at its berth only
    /// until its run, so it does not cut off `other` for good (see
    /// ``followerCutOff(by:memo:)``). The run is the first of the stop's
    /// pending runs the trains already waiting there do not take, and only
    /// a pull-out timetabled to be there by that run's start counts: one
    /// due after it does not leave on it.
    func pullOutLeavesBefore(_ candidate: Train, arrivalOf other: Train, paths: inout PathMemo) -> Bool {
        guard let first = candidate.timetable.first, station(id: first.station)?.isDepot == true,
              let last = candidate.timetable.last, station(id: last.station)?.isDepot == false,
              let line = lines.first(where: { $0.hasRuns && $0.trains.contains(candidate.id) }),
              case .travellingToStop(let stop, _)? = other.execution, other.timetable[stop].station == last.station
        else { return false }
        let starts = pendingRunStarts(of: line, from: last.station, paths: &paths).sorted()
        let waiting = runTrainsWaiting(of: line, at: last.station, paths: &paths).count
        guard starts.indices.contains(waiting), last.arrival.seconds <= starts[waiting] else { return false }
        let due = other.timetable[stop].arrival.seconds + max(0, lateness(of: other.id) ?? 0)
        return starts[waiting] + Self.pullOutClearsFollower <= due
    }

    /// Decision 1071, continued: how long before a follower is due a
    /// pull-out's run must leave for the pull-out not to hold it.
    static let pullOutClearsFollower: Int64 = 10 * GameTime.secondsPerMinute

    // MARK: - Lines without a depot, or without room in one

    /// Decision 816: a last resort of the deadlock's ways out, for a line
    /// with runs and no depot, whose trains stand between runs at its
    /// stops. In the deadlock `stuck`, the first of such a line's trains
    /// without a service and with no run due, holding track a train of the
    /// deadlock waits for, with its empty run to an end of the line
    /// with room for it (see ``endsWithRoom(of:besides:for:)``), the
    /// first of those whose way it can take now; or `nil`. A line with a
    /// depot sends such a train in (decision 297); without one nothing
    /// moved it before its next run. On Hong Kong's South Island Line under
    /// the realistic rules, the runs dropped for lateness on the first day
    /// were seven from Admiralty and five from South Horizons, so seven
    /// trains ended the night bound for Admiralty's five tracks: the last
    /// two waited at Ocean Park and Wong Chuk Hang until the first runs of
    /// the morning, while two of South Horizons' five tracks stood empty.
    ///
    /// Decision 1911: and of a line with depots, while none of them has a
    /// siding for the train and it is not in one: on the Pingtung Line
    /// the 12 sidings at Chaozhou were full at midnight and four sets stood
    /// on Pingtung's four tracks, with no way on for the last trains.
    func runTrainToAnotherEnd(in stuck: [TrainID: (candidate: Train, departs: Bool)], memo: inout DispatchMemo) -> (index: Int, line: ServiceLine, trip: LineTrip)? {
        guard isTrafficControlEnabled, !stuck.isEmpty else { return nil }
        var needs: [Set<TrackResource>]?
        for line in lines where line.hasRuns {
            for id in line.trains {
                guard stuck[id] == nil, let index = trains.firstIndex(where: { $0.id == id }) else { continue }
                var train = trains[index]
                guard train.execution == nil, train.placement != nil, train.movement.rate > 0,
                      let here = stationsStoppedAt(by: id).first, dueRunDeparture(of: train, on: line, memo: &memo.directions) == nil,
                      line.depots.isEmpty || isSpreadOut(line, memo: &memo.directions.paths) && !isInDepot(train, of: line) && !line.depots.contains(where: { depotHasRoom($0, for: train, paths: &memo.directions.paths) })
                else { continue }
                if needs == nil { needs = stuck.keys.sorted().map { routeEnvelope(of: stuck[$0]!.candidate).resources } }
                let own = held(train)
                guard needs!.contains(where: { network.fouls(own, $0) }) else { continue }
                // As it leaves: empty, so bound for a free berth there
                // (``pullOutBerths(of:leaving:to:)``).
                train.isDeadheading = true
                for end in endsWithRoom(of: line, besides: here, for: train, memo: &memo.directions.paths) {
                    guard let trip = emptyRun(of: line, for: train, to: [end]),
                          let leaving = firstDeparture(of: train, on: trip, calling: line.stops),
                          case .granted = reservingDeparture(leaving, memo: &memo.directions)
                    else { continue }
                    return (index, line, trip)
                }
            }
        }
        return nil
    }

    /// Decision 816: the ends of `line` (its first and last stop; a ring
    /// has none) other than `here`, with a berth free for `train` (see
    /// ``freeEndBerths(_:for:)``) beyond one for each train on its way to
    /// end its timetable there: the end with the most such berths first,
    /// then the line's first. Not a stop between: a train left on a
    /// through platform there stands in every later train's way, and
    /// faces only one way out.
    ///
    /// Decision 1398 (ENDS-WITH-ROOM-COMING-INCONSISTENT): but not a
    /// train on its way that is kept to berths none of which is one of
    /// `train`'s own there (``keepsClear(_:of:at:memo:)``), as
    /// ``endHasRoom(_:for:memo:)`` has counted since decision 1286. The
    /// free berths were already `train`'s own alone, while every train
    /// bound for the station still counted against them: another line's
    /// train bound for that line's platforms, which `train` never takes,
    /// left an end with a free platform of its own looking full, and the
    /// train in the way was not sent there. Where `train` keeps to no
    /// berths of its own, every train on its way counts, as before.
    func endsWithRoom(of line: ServiceLine, besides here: StationID, for train: Train, memo: inout PathMemo) -> [StationID] {
        guard !line.isRing, let first = line.stops.first, let last = line.stops.last, first != last else { return [] }
        var ends: [(station: StationID, room: Int)] = []
        for station in [first, last] where station != here {
            let own = ownBerths(of: train, at: station, memo: &memo)
            var coming = 0
            for other in trains where other.id != train.id && other.execution != nil && other.timetable.last?.station == station {
                if keepsClear(other, of: own, at: station, memo: &memo) { continue }
                coming += 1
            }
            let room = freeEndBerths(station, for: train, memo: &memo).count - coming
            if room > 0 { ends.append((station, room)) }
        }
        if ends.count == 2, ends[1].room > ends[0].room { ends.swapAt(0, 1) }
        return ends.map(\.station)
    }

    // MARK: - Waking

    /// The whole minutes from now until the first minute at which `line`,
    /// a line with runs and depots, may send a train into or out of a
    /// depot (decision 221), or `nil` if none can before something
    /// changes: now if one can now; else the first of the moments at which
    /// what decides it changes without a train changing: for each run
    /// still to leave a stop, when it comes within the look ahead (into the
    /// depot), within the look ahead of its earliest dispatch and within
    /// the lead of the run out to it (out of the depot), when its first
    /// departure passes (a train waiting for it then counts as too late
    /// for it, decision 296) and when its last moment to leave passes. So
    /// this is exact.
    func minutesUntilRunDepotMove(of line: ServiceLine, memo: inout DispatchMemo) -> Int64? {
        guard !line.depots.isEmpty, line.hasRuns else { return nil }
        let now = clock.now
        guard now.seconds >= 0 else { return Self.minutes(from: now, until: .zero) }
        if runDepotMove(of: line, memo: &memo) != nil { return 0 }
        var soonest: Int64?
        func wake(at seconds: Int64) {
            guard seconds > now.seconds else { return }
            soonest = min(soonest ?? .max, Self.minutes(from: now, until: GameTime(seconds: seconds)))
        }
        var seen: Set<StationID> = []
        for station in line.stops where seen.insert(station).inserted {
            for way in runWays(of: line) {
                let starts = pendingRunStarts(of: line, from: station, way: way, paths: &memo.directions.paths)
                guard !starts.isEmpty else { continue }
                let lead = runPullOut(of: line, to: station, way: way, memo: &memo)?.trip.deadhead.map { Self.lead(of: $0) * GameTime.secondsPerMinute }
                // Decision 1701: and of the trains that turn back on their
                // way there, or have.
                let turning = lead == nil && way == nil ? turnBackLeads(of: line, to: station, memo: &memo) : []
                for start in starts {
                    for lead in turning { wake(at: start - LineRun.earliestDispatch - lead) }
                    wake(at: start - Self.runDepotLookahead)
                    // Decision 609: a run coming within the hour.
                    if isTrafficControlEnabled, Self.countsSurplus(on: line, at: station, way: way, blockSections: blockSections) { wake(at: start - Self.runDepotSurplusLookahead) }
                    wake(at: start - LineRun.earliestDispatch - Self.runDepotLookahead)
                    if let lead { wake(at: start - LineRun.earliestDispatch - lead) }
                    // Decision 296: once its first departure has passed, a
                    // train waiting for it counts as too late for it.
                    wake(at: start + 1)
                    wake(at: start + LineRun.latestDispatch + 1)
                }
            }
        }
        // Decision 1994: when a train inside a depot is to come forward.
        // One that waits on a headshunt for a run is asked again every
        // minute.
        for move in trainsToComeForward(of: line, memo: &memo) { wake(at: move.at) }
        if soonest != 1, hasTrainOnAHeadshunt(of: line, paths: &memo.directions.paths) { return 1 }
        return soonest
    }

    /// The train of `line`, a line with runs, to send out of a depot or,
    /// with none, into one now, with its empty run (decision 221).
    /// Decision 1994: or, between the two, forward inside a depot to leave
    /// it, and last, back inside one from where it ran in.
    func runDepotMove(of line: ServiceLine, memo: inout DispatchMemo) -> (index: Int, trip: LineTrip)? {
        runTrainLeavingDepot(of: line, memo: &memo) ?? trainComingForward(of: line, memo: &memo)
            ?? runTrainEnteringDepot(of: line, memo: &memo) ?? trainPuttingAway(of: line, memo: &memo)
    }
}
