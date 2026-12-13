// Decision 1306 (GAMECORE-TICK-PERF): a line's runs, looked up rather than
// gone through. A line with a real timetable has hundreds of runs, and
// each question asked of them (which are due now, when the next starts or
// stops being due, which still leave a stop) went through every one, for
// each day it looked at, for every train that asked: on a map with nine
// such lines and 138 trains, most of a day's ticks. Whether a run is due
// reads its first departure alone, so with the runs in the order of their
// first departures those of any moment lie between two places, each found
// by halving; and the runs that leave a stop are one list. The answers are
// those the scans give, in the same order: with an
// ``GameWorld/AnswerAudit`` every one is checked against its scan.
// Derived from the runs alone; never world or save state.
//
// Decision 1404 (REVIEW-L52 P3-2, LANE-LOOKUP-LINEAR): the lane of the runs
// that call at a list of stops (decision 1304) is looked up the same way,
// in a table by the stops, rather than by going through every run each
// time a leg with a lane's preference is asked about.

/// The runs of one line (``ServiceLine/runs``) in the orders they are
/// asked for. It keeps the runs it was worked out from, so whoever keeps
/// one (``GameWorld/PathMemo/runIndex(of:)``) knows whether it is a line's
/// still. A class, as nothing changes it: kept and handed on without
/// copying its lists.
final class LineRunIndex: Sendable {
    /// The runs it is of.
    let runs: [LineRun]
    /// The runs that have a time (every run of a line has, see
    /// ``LineRun/isValid(stopCount:ring:)``), as indices into ``runs``, by
    /// first departure, then by index.
    let byDeparture: [Int]
    /// The first departure of each of ``byDeparture``, in seconds of its
    /// service day.
    let departures: [Int64]
    /// Those runs by the stop they leave first (``LineRun/from``), each
    /// stop's in the runs' own order.
    let byFirstStop: [Int: [Int]]
    /// Each run's last second (``LineRun/lastSecond``), by its index.
    let lastSeconds: [Int64?]
    /// Decision 1404: the lane of the runs that call at a list of stops, by
    /// the stops in the order they are called at (``LineRun/calls``): that
    /// of the first such run in the runs' order, as
    /// ``ServiceLine/lane(calling:)`` finds it going through every run.
    /// Only the lists whose first run has a lane are kept: runs of no lane
    /// keep nothing here, and a list not kept has no lane.
    let lanes: [[Int]: RunLane]
    /// Decision 1404: whether the lanes are not in ``lanes`` and are found
    /// going through every run still: some run has a lane and some run a
    /// way round a ring. A ring's run calls round its line's stops
    /// (``LineRun/calls(stopCount:)``), which the runs alone do not say,
    /// and the index is of the runs alone. No line has such runs
    /// (``ServiceLine/canHave(_:)``).
    let lanesGoThroughEveryRun: Bool

    init(_ runs: [LineRun]) {
        self.runs = runs
        let timed = runs.indices.filter { !runs[$0].times.isEmpty }
        let ordered = timed.sorted { (runs[$0].times[0].departure, $0) < (runs[$1].times[0].departure, $1) }
        byDeparture = ordered
        departures = ordered.map { runs[$0].times[0].departure }
        var stops: [Int: [Int]] = [:]
        for index in timed { stops[runs[index].from, default: []].append(index) }
        byFirstStop = stops
        lastSeconds = runs.map(\.lastSecond)
        let laned = LineRunIndex.laneTable(of: runs)
        lanes = laned.byCalls
        lanesGoThroughEveryRun = laned.goThroughEveryRun
    }

    /// Decision 1404: ``lanes`` and ``lanesGoThroughEveryRun`` of `runs`.
    ///
    /// ``ServiceLine/lane(calling:)`` takes the first run that leaves the
    /// list's first stop, ends at its last, has a time for each of its
    /// stops and calls at them in that order. Said of the run alone, that
    /// is a run whose own calls begin at its ``LineRun/from``, end at its
    /// ``LineRun/to`` and are as many as its times; so the first such run
    /// of each list of calls is the one it takes, and a run that is not
    /// such a run is one it never takes, whatever is asked.
    ///
    /// Runs of no lane are told with one look at each and keep nothing:
    /// whichever run is taken, its lane is none.
    static func laneTable(of runs: [LineRun]) -> (byCalls: [[Int]: RunLane], goThroughEveryRun: Bool) {
        guard runs.contains(where: { $0.lane != nil }) else { return ([:], false) }
        guard !runs.contains(where: { $0.way != nil }) else { return ([:], true) }
        var lanes: [[Int]: RunLane] = [:]
        var listed: Set<[Int]> = []
        for run in runs {
            // A run calls at no fewer stops than it runs through less those
            // it passes, so one with fewer times than that is never taken,
            // and its stops are not listed to find that out.
            let (span, apart) = run.to.subtractingReportingOverflow(run.from)
            guard !apart, span.magnitude < UInt(run.times.count + run.passes.count) else { continue }
            let calls = run.calls
            guard run.times.count == calls.count, calls.first == run.from, calls.last == run.to, listed.insert(calls).inserted else { continue }
            if let lane = run.lane { lanes[calls] = lane }
        }
        return (lanes, false)
    }

    /// The first place in ``byDeparture`` whose run leaves at `second` or
    /// later; their count when none does.
    func firstPlace(departingFrom second: Int64) -> Int {
        var low = 0, high = departures.count
        while low < high {
            let middle = (low + high) / 2
            if departures[middle] < second { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The first place in ``byDeparture`` whose run leaves after `second`;
    /// their count when none does.
    func firstPlace(departingAfter second: Int64) -> Int {
        var low = 0, high = departures.count
        while low < high {
            let middle = (low + high) / 2
            if departures[middle] <= second { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

extension LineRun {
    /// The last second any of its calls is timed at, in seconds of its
    /// service day; `nil` for a run with no time.
    var lastSecond: Int64? {
        guard var last = times.first.map({ max($0.arrival, $0.departure) }) else { return nil }
        for time in times.dropFirst() { last = max(last, max(time.arrival, time.departure)) }
        return last
    }

    /// ``fits(onDay:)`` of a run whose ``lastSecond`` is `last`.
    static func fits(lastSecond last: Int64?, onDay day: Int64) -> Bool {
        let (base, over) = day.multipliedReportingOverflow(by: GameTime.secondsPerDay)
        guard !over, let last else { return false }
        let margin = last + LineRun.latestDispatch + ServiceDwell.terminalMinimum + 1
        return !base.addingReportingOverflow(margin).overflow
    }

    /// ``fits(onDay:)`` as it was first written, listing every call's last
    /// second to find the greatest: what an ``GameWorld/AnswerAudit``
    /// checks the others against.
    func fitsListingEveryCall(onDay day: Int64) -> Bool {
        let (base, over) = day.multipliedReportingOverflow(by: GameTime.secondsPerDay)
        guard !over, let last = times.map({ max($0.arrival, $0.departure) }).max() else { return false }
        let margin = last + LineRun.latestDispatch + ServiceDwell.terminalMinimum + 1
        return !base.addingReportingOverflow(margin).overflow
    }
}

extension ServiceLine {
    /// ``dueRuns(at:)`` from `index`, the index of this line's runs: of
    /// each day looked at, only the runs whose first departure lies within
    /// the time a run is due, from ``LineRun/latestDispatch`` before now to
    /// ``LineRun/earliestDispatch`` after. The same runs in the same
    /// order: a run and a day have one start, so earliest first, then in
    /// run order, is one order however they were come by.
    ///
    /// - Precondition: `index.runs == runs`.
    func dueRuns(at now: GameTime, index: LineRunIndex) -> [(run: Int, day: Int64)] {
        guard hasRuns else { return [] }
        let today = GameTime.floorDivide(now.seconds, GameTime.secondsPerDay)
        var due: [(run: Int, day: Int64, start: Int64)] = []
        for day in (today - 2)...(today + 1) where day >= 0 {
            // A day that begins past the end of time fits no run.
            let (base, over) = day.multipliedReportingOverflow(by: GameTime.secondsPerDay)
            guard !over else { continue }
            // Now, in seconds of that day: at most three days, as the day
            // is none before the day before yesterday.
            let second = now.seconds - base
            let first = index.firstPlace(departingFrom: second - LineRun.latestDispatch)
            let end = index.firstPlace(departingAfter: second + LineRun.earliestDispatch)
            guard first < end else { continue }
            for place in first..<end {
                let run = index.byDeparture[place]
                guard sends(runs[run]), runs[run].runs(onDay: day), (runDays[run] ?? -1) < day,
                      LineRun.fits(lastSecond: index.lastSeconds[run], onDay: day)
                else { continue }
                due.append((run, day, base + index.departures[place]))
            }
        }
        due.sort { ($0.start, $0.run) < ($1.start, $1.run) }
        let found = due.map { (run: $0.run, day: $0.day) }
        if let audit = GameWorld.answerAudit {
            audit.dueRunsFromTheIndex += 1
            let scanned = dueRuns(at: now)
            precondition(found.count == scanned.count && zip(found, scanned).allSatisfy { $0.run == $1.run && $0.day == $1.day },
                         "the due runs found from the index are not those found going through every run")
            auditFits(from: today - 2, through: today + 1, index: index, audit: audit)
        }
        return found
    }

    /// ``nextRunChange(after:)`` from `index`, the index of this line's
    /// runs. A run stops being due a second after ``LineRun/latestDispatch``
    /// past its start and starts being due ``LineRun/earliestDispatch``
    /// before it, so of each day's runs that neither has passed for, in
    /// the order of their starts: the first still to stop being due
    /// that has started being due, and the first still to start. The
    /// soonest of those over the days is the soonest of every run's.
    ///
    /// - Precondition: `index.runs == runs`.
    func nextRunChange(after now: GameTime, index: LineRunIndex) -> GameTime? {
        guard hasRuns else { return nil }
        let today = GameTime.floorDivide(now.seconds, GameTime.secondsPerDay)
        let count = index.byDeparture.count
        var soonest: Int64?
        for day in (today - 2)...(today + 8) where day >= 0 {
            let (base, over) = day.multipliedReportingOverflow(by: GameTime.secondsPerDay)
            guard !over else { continue }
            // Now, in seconds of that day (at most three days; nine days
            // before its midnight at the least).
            let second = now.seconds - base
            func counts(_ place: Int) -> Bool {
                let run = index.byDeparture[place]
                return sends(runs[run]) && runs[run].runs(onDay: day) && (runDays[run] ?? -1) < day
                    && LineRun.fits(lastSecond: index.lastSeconds[run], onDay: day)
            }
            // Those that have started being due and not stopped: the
            // first that counts stops soonest.
            let started = index.firstPlace(departingAfter: second + LineRun.earliestDispatch)
            var place = index.firstPlace(departingAfter: second - LineRun.latestDispatch - 1)
            while place < started {
                if counts(place) {
                    soonest = min(soonest ?? .max, base + index.departures[place] + LineRun.latestDispatch + 1)
                    break
                }
                place += 1
            }
            // Those still to start being due: the first that counts
            // starts soonest. A start past the end of time fits no clock,
            // nor does any after it; and once one starts no sooner than
            // the soonest found, none after it does.
            place = started
            while place < count {
                let (start, past) = base.addingReportingOverflow(index.departures[place])
                guard !past, soonest.map({ start - LineRun.earliestDispatch < $0 }) ?? true else { break }
                if counts(place) {
                    soonest = start - LineRun.earliestDispatch
                    break
                }
                place += 1
            }
        }
        let found = soonest.map { GameTime(seconds: $0) }
        if let audit = GameWorld.answerAudit {
            audit.runChangesFromTheIndex += 1
            precondition(found == nextRunChange(after: now), "the next run change found from the index is not the one found going through every run")
            auditFits(from: today - 2, through: today + 8, index: index, audit: audit)
        }
        return found
    }

    /// The runs that leave stop `stop` first (an index into the line's
    /// stops), as indices into the line's runs in their order, from
    /// `index`, the index of this line's runs.
    func runs(leaving stop: Int, index: LineRunIndex) -> [Int] {
        index.byFirstStop[stop] ?? []
    }

    /// The first departures of the runs that leave stop `stop` first, as
    /// ``GameWorld/pendingRunStarts(of:from:way:)`` lists them at second
    /// `now`, from `index`, the index of this line's runs: the stop's runs
    /// alone, in the runs' order and each run's days in theirs.
    ///
    /// - Precondition: `index.runs == runs`.
    func pendingRunStarts(leaving stop: Int, way: RingDirection?, at now: Int64, index: LineRunIndex) -> [Int64] {
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        var starts: [Int64] = []
        for place in index.byFirstStop[stop] ?? [] {
            let run = runs[place]
            guard way == nil || run.way == way, sends(run) else { continue }
            for day in (today - 2)...(today + 1) where day >= 0 && run.runs(onDay: day) && (runDays[place] ?? -1) < day
                && LineRun.fits(lastSecond: index.lastSeconds[place], onDay: day) {
                let start = run.start(onDay: day)
                if start + LineRun.latestDispatch >= now { starts.append(start) }
            }
        }
        return starts
    }

    /// ``lane(calling:)`` from `index`, the index of this line's runs
    /// (decision 1404): the lane kept for the stops of `order`
    /// (``LineRunIndex/lanes``), one look whatever the number of runs,
    /// where going through them compared each run's ends and count and
    /// listed the calls of those that agreed. A line whose runs have no
    /// lane answers before the stops are even hashed.
    ///
    /// - Precondition: `index.runs == runs`.
    func lane(calling order: [Int], index: LineRunIndex) -> RunLane? {
        let found: RunLane?
        if index.lanesGoThroughEveryRun {
            found = lane(calling: order)
        } else {
            found = index.lanes.isEmpty ? nil : index.lanes[order]
        }
        if let audit = GameWorld.answerAudit {
            audit.lanesFromTheIndex += 1
            precondition(found == lane(calling: order), "the lane found from the index is not the one found going through every run")
        }
        return found
    }

    /// With an ``GameWorld/AnswerAudit``: whether each run fits each day
    /// from `first` through `last`, as the index has it and as
    /// ``LineRun/fits(onDay:)`` finds it, checked against listing every
    /// call's last second (``LineRun/fitsListingEveryCall(onDay:)``).
    private func auditFits(from first: Int64, through last: Int64, index: LineRunIndex, audit: GameWorld.AnswerAudit) {
        for (place, run) in runs.enumerated() {
            for day in first...last {
                let listed = run.fitsListingEveryCall(onDay: day)
                audit.fitsChecked += 1
                precondition(run.fits(onDay: day) == listed && LineRun.fits(lastSecond: index.lastSeconds[place], onDay: day) == listed,
                             "whether a run fits a day is not what listing every call's last second finds")
            }
        }
    }
}

extension GameWorld.PathMemo {
    /// The index of `line`'s runs (see ``LineRunIndex``): the one kept for
    /// the line while it is of the line's runs still, worked out again
    /// when they are others. Runs that share their storage compare at
    /// once, the usual case; a line's runs change only by a command.
    mutating func runIndex(of line: ServiceLine) -> LineRunIndex {
        if let known = runIndexes[line.id], known.runs == line.runs { return known }
        let index = LineRunIndex(line.runs)
        runIndexes[line.id] = index
        return index
    }
}

extension GameWorld {
    /// ``ServiceLine/dueRuns(at:)`` of `line` now, kept in `memo` (decision
    /// 1306): from the index of the line's runs (``LineRunIndex``), and
    /// given again while all it reads is as it was: the second, the line's
    /// runs, the days they last sent trains out and the hours it sends
    /// them in. Every idle train of a line asked for its line's due runs,
    /// each time anything asked whether it was due to leave: the same list
    /// worked out twenty to fifty times in one step. The days change as
    /// the dispatcher sends a run's train out, and then the list is worked
    /// out again; nothing is dropped by hand.
    func dueRuns(of line: ServiceLine, memo: inout DirectionMemo) -> [(run: Int, day: Int64)] {
        let now = clock.now
        if let known = memo.dueRuns[line.id], known.now == now, known.runHours == line.runHours, known.runs == line.runs, known.runDays == line.runDays {
            if let audit = Self.answerAudit {
                audit.dueRunsKept += 1
                let again = line.dueRuns(at: now)
                precondition(known.due.count == again.count && zip(known.due, again).allSatisfy { $0.run == $1.run && $0.day == $1.day },
                             "the due runs kept are not those worked out again")
            }
            return known.due
        }
        let due = line.dueRuns(at: now, index: memo.paths.runIndex(of: line))
        memo.dueRuns[line.id] = DirectionMemo.DueRuns(now: now, runs: line.runs, runDays: line.runDays, runHours: line.runHours, due: due)
        return due
    }

    /// ``ServiceLine/nextRunChange(after:)`` of `line`, from the index of
    /// its runs kept in `paths` (decision 1306).
    func nextRunChange(of line: ServiceLine, after now: GameTime, paths: inout PathMemo) -> GameTime? {
        line.nextRunChange(after: now, index: paths.runIndex(of: line))
    }

    /// ``pendingRunStarts(of:from:way:)`` from the index of the line's
    /// runs kept in `paths` (decision 1306): the runs that leave `station`
    /// alone, in the same order, and none from a station the line does not
    /// call at (a depot of its). A line with runs calls at no station
    /// twice (``ServiceLine/canHave(_:)``); were one to, every run is gone
    /// through as before.
    func pendingRunStarts(of line: ServiceLine, from station: StationID, way: RingDirection? = nil, paths: inout PathMemo) -> [Int64] {
        let stop = line.stops.firstIndex(of: station)
        if let stop, line.stops.lastIndex(of: station) != stop { return pendingRunStarts(of: line, from: station, way: way) }
        let starts = stop.map { line.pendingRunStarts(leaving: $0, way: way, at: clock.now.seconds, index: paths.runIndex(of: line)) } ?? []
        if let audit = Self.answerAudit {
            audit.pendingStartsFromTheIndex += 1
            precondition(starts == pendingRunStarts(of: line, from: station, way: way),
                         "the runs still to leave a stop found from the index are not those found going through every run")
        }
        return starts
    }
}
