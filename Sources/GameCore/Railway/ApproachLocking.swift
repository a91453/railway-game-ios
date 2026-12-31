// Approach locking (ARCHITECTURE decision 294). With traffic control and
// block sections on, a service of a line with runs (decision 133) set off
// on a long leg took its whole route at once when it was free: a train
// leaving Taichung for Zuoying held Zuoying's turnouts for the 50 minutes
// it took to get there, and no set standing at Zuoying could leave north
// through them, so the runs they were for were dropped. A real railway sets
// the route into a station only as the train comes near it.
//
// So such a train holds its route only as far as the last block boundary
// ``approachHold`` short of its stop until it comes within
// ``approachReach`` of the stop; from there it takes the rest as any train
// takes more of its route (decision 212), as a block falls free. What it
// holds before is plain line it holds whole as before, so no train can
// come at it there; what it leaves is the end of its way, which a train
// can only use without the line it holds. Derived from the train and the
// network, never saved; with traffic control or block sections off, and
// for any other train, nothing changes.

extension GameWorld {
    /// How near its stop a service of a line with runs comes before it
    /// takes the rest of its route (decision 294): 896,000 units, 14 km,
    /// the ``approachHold`` it leaves, the 8.3 km a high-speed set needs to
    /// stop from 300 km/h, and a block more.
    static let approachReach: Int64 = 896_000

    /// How much of its route at least such a service leaves untaken while
    /// it is farther than ``approachReach`` from its stop: 256,000 units,
    /// 4 km, more than a station's turnouts and platforms.
    static let approachHold: Int64 = 256_000

    /// How far along its route (see ``AuthorityEnvelopes``) `train` may
    /// hold now (decision 294), or `nil` when it may hold all of it: with
    /// traffic control and block sections on, a service of a line with runs
    /// travelling to a stop more than ``approachReach`` away holds it only
    /// to the last block boundary ``approachHold`` or more short of the
    /// stop. `nil` also when there is no such boundary beyond its head.
    ///
    /// Decision 849: without block sections, the home signal instead (see
    /// ``homeLimit(of:_:)``); and, its later part, with them too once the
    /// stop is within ``approachReach``, where decision 294 held all.
    ///
    /// Decision 1822: without them on a high-speed line, no farther ahead
    /// than ``approachReach`` while the stop is beyond it (see
    /// ``longLegLimit(of:_:memo:)``).
    func approachLimit(of train: Train, _ envelopes: AuthorityEnvelopes, memo: inout PathMemo) -> Int64? {
        guard isTrafficControlEnabled, case .travellingToStop? = train.execution, envelopes.length < .max else { return nil }
        guard blockSections else { return longLegLimit(of: train, envelopes, memo: &memo) ?? homeLimit(of: train, envelopes) }
        guard followsRealTimetable(train) else { return nil }
        guard envelopes.length > Self.approachReach else { return homeLimit(of: train, envelopes) }
        guard let end = approachEnd(of: train, envelopes) else { return nil }
        // Decision 1125: and no farther ahead of its head than
        // ``approachAhead``, block by block as it goes.
        let ahead = blockBoundary(envelopes, atOrBefore: Self.approachAhead)
        return ahead >= 1 ? min(ahead, end) : end
    }

    /// Decision 1125: how far ahead of its head a service of a line with
    /// runs on a long leg (see ``approachLimit(of:_:memo:)``) holds its route
    /// while its stop is farther than ``approachReach``: that reach, 14 km,
    /// the distance a high-speed set stops in and a block more. Decision
    /// 294 let it hold all its leg but the last ``approachHold``: a
    /// Kyushu Shinkansen set leaving Kagoshima-Chuo for Kumamoto without a
    /// call between held the 170 km to Kumamoto for its 45 minutes, the
    /// turnout out of Kumamoto's depot at Tomiai among them, and no set
    /// could come out of the depot ahead of it for a run from Kumamoto,
    /// though it would have left Kumamoto before that train was there.
    static let approachAhead: Int64 = approachReach

    /// Decision 294's limit, where the approach of a long leg's stop
    /// begins: the last block boundary ``approachHold`` or more short of
    /// the stop, for a service of a line with runs, with traffic control
    /// and block sections on, travelling to a stop more than
    /// ``approachReach`` away; `nil` for any other train, or without such
    /// a boundary beyond its head. Decision 1125: what such a train must
    /// find free, or trains to follow on, to set off (see
    /// ``reservingApproach(_:envelopes:limit:taking:following:memo:)``),
    /// though it then holds less of it (``approachLimit(of:_:memo:)``).
    func approachEnd(of train: Train, _ envelopes: AuthorityEnvelopes) -> Int64? {
        guard isTrafficControlEnabled, blockSections, case .travellingToStop? = train.execution, envelopes.length < .max,
              followsRealTimetable(train), envelopes.length > Self.approachReach
        else { return nil }
        let limit = blockBoundary(envelopes, atOrBefore: envelopes.length - Self.approachHold)
        return limit >= 1 ? limit : nil
    }

    /// The approach limit (see ``approachLimit(of:_:memo:)``) of `train`,
    /// holding `held` of its route along `envelopes`, that keeps it now:
    /// with block sections and its stop more than ``approachReach`` away
    /// any (decision 294); a home signal's (decision 849) only one it
    /// holds as far as already, as a train given its route that far at
    /// once with the rest free holds it (see ``reserving(_:following:memo:)``).
    /// A train following others short of it takes its route as before.
    /// Decision 1822: on a high-speed line's long leg without block
    /// sections, any as well.
    func approachLimit(of train: Train, holding held: Int64, _ envelopes: AuthorityEnvelopes, memo: inout PathMemo) -> Int64? {
        if isTrafficControlEnabled, let limit = longLegLimit(of: train, envelopes, memo: &memo) { return held >= Self.approachRefill && held < limit ? held : limit }
        guard let limit = approachLimit(of: train, envelopes, memo: &memo) else { return nil }
        // Decision 1125: a long leg's train takes more only once it holds
        // less than ``approachRefill`` ahead, not at every block it passes.
        if blockSections, held >= Self.approachRefill, held < limit, let end = approachEnd(of: train, envelopes), limit < end { return held }
        return blockSections || held >= limit ? limit : nil
    }

    /// Decision 1125: how little of its route ahead a long leg's train
    /// (see ``approachAhead``) holds before it takes more, up to
    /// ``approachAhead`` again: half of it, 7 km. Taking a block more at
    /// each block passed had every step of an advance end at the second
    /// some train could (the Kyushu and Sanyo Shinkansen's day took three
    /// times as long to play).
    static let approachRefill: Int64 = approachAhead / 2


    /// Decision 1911: how far ahead of a train setting off on a long leg of
    /// double track its way must be free: twice ``approachAhead``, 28 km,
    /// what it takes at once and as much again. With 16 km the North-Link
    /// Line's day was the same.
    static let setOffReach: Int64 = 2 * approachAhead

    /// Decision 294: `candidate`, about to set off, with its route held
    /// only to `limit` along `envelopes` (see ``approachLimit(of:_:memo:)``),
    /// or, `following`, as far as the trains ahead leave it short of that
    /// (Stage U2), or the lowest numbered other train holding track it
    /// needs that far.
    ///
    /// Decision 1125: with its route free as far as `limit`, it takes it
    /// only to `taking` (no farther than `limit`), and the rest block by
    /// block as it goes (see ``extendAuthorities()``).
    ///
    /// Decision 1674: it follows no train over single track (see
    /// ``runsOnSingleTrack(_:along:memo:)``): there it sets off with its
    /// way free as far as `limit`, or not at all.
    ///
    /// Decision 1911: with no single track ahead, it must find its way
    /// free, or trains to follow on, no farther than ``setOffReach``. A
    /// train ending its service on the same track of the terminal, which
    /// it may never follow, kept the next one back for all its leg: on the
    /// North-Link Line some 70 km and three quarters of an hour, though it
    /// would be gone, or another track free, long before. Only on a
    /// line whose trains run far apart (``isSpreadOut(_:memo:)``).
    func reservingApproach(_ candidate: Train, envelopes: AuthorityEnvelopes, limit: Int64, taking: Int64, following: Bool,
                           advancingBehindStanding: Bool = false, memo: inout DirectionMemo) -> Reserving {
        var limit = limit
        if limit > Self.setOffReach, isOnASpreadOutLine(candidate, memo: &memo), !singleTrackAhead(envelopes, memo: &memo.paths) {
            let near = blockBoundary(envelopes, atOrBefore: Self.setOffReach)
            if near >= 1 { limit = max(taking, min(limit, near)) }
        }
        // Decision 1199 (TICK-PERF): test the approach via `TrackCover`
        // rather than materializing thousands of spans into a `Set`, and reuse
        // the cover and envelopes if falling back to `followingAuthority`.
        let approachCover = cover(of: approachStretches(of: candidate, envelopes, to: limit), foulingEnds: foulingEndsTable(memo: &memo.paths))
        let holders = trackHolders(memo: &memo)
        guard let holder = holder(of: approachCover, except: candidate.id, holders: holders) else {
            var train = candidate
            train.reservation = (taking < limit ? authorityEnvelope(envelopes, to: taking) : Set(approachCover.resources)).sorted()
            return .granted(train)
        }
        // Decision 1674: not onto single track, where the end of what it
        // took may lie between two loops, in the way of the train due on
        // the track ahead: it crosses at a loop instead (see
        // ``settingOffToCross(memo:)``).
        if following, !runsOnSingleTrack(candidate, along: approachStretches(of: candidate, envelopes, to: limit), memo: &memo),
           let train = followingAuthority(of: candidate, route: approachCover, limit: advancingBehindStanding ? taking : limit,
                                                     envelopes: envelopes, advancingBehindStanding: advancingBehindStanding, memo: &memo) {
            return .granted(train)
        }
        return .held(by: holder)
    }

    /// What `train` covers from its tail to `distance` along `envelopes`:
    /// its body, then its route as far as that.
    func approachStretches(of train: Train, _ envelopes: AuthorityEnvelopes, to distance: Int64) -> [TrackStretch] {
        guard !envelopes.stretches.isEmpty else { return bodyStretches(of: train) }
        let end = authorityEnd(envelopes, to: distance)
        return bodyStretches(of: train) + Array(envelopes.stretches[..<end.index]) + [end.part]
    }

    // MARK: - The home signal (decision 849)

    /// Decision 849: how near the first junction before its stop a service
    /// of a line with runs comes, without block sections, before it takes
    /// the rest of its route: 64,000 units, 1 km, where a home signal's
    /// distant signal stands on a metro. Decision 1129: at most; on a
    /// short leg a third of the way from where the train left to that
    /// junction (``homeReach(over:)``).
    static let homeReach: Int64 = 64_000

    /// Decision 1129: the shortest way from where a train left to the
    /// first junction before its stop that still has a home signal:
    /// 16,000 units, 250 m, about two trains' length.
    static let shortestHomeLeg: Int64 = 48_000

    /// Decision 1129: how near the first junction before its stop a train
    /// that left `distance` before it comes, without block sections,
    /// before it takes the rest of its route: ``homeReach``, or a third of `distance` when that is
    /// less. With 1 km whatever the leg, a train leaving the station
    /// before a terminus 1,075 m from its throat held the throat for all
    /// but the first 75 m, and one 900 m from it for the whole leg, so on
    /// the Fukuoka subway (Muromi to Meinohama, Higashi-Hie to Fukuoka
    /// Airport, Hakozaki-Kyudai-mae to Kaizuka) the trains due out of
    /// the terminus waited for each arrival's whole last leg.
    static func homeReach(over distance: Int64) -> Int64 {
        min(homeReach, distance / 3)
    }

    /// Decision 849: how far before its stop a junction on its route counts
    /// as the station's throat: 64,000 units, 1 km, more than a metro or
    /// a branch line's platforms and turnouts.
    static let throatReach: Int64 = 64_000

    /// Decision 849: how far along its route `train`, a service of a line
    /// with runs travelling to a stop with traffic control on (and block
    /// sections off, or the stop within ``approachReach``), may hold now,
    /// or `nil` when it may hold all of it:
    /// short of the first junction or crossing its route reaches within
    /// ``throatReach`` of the stop (the station's throat), while that is
    /// more than its reach away (``homeReach``, 1 km, with block sections;
    /// without them ``homeReach(over:)``, decision 1129: 1 km or a third
    /// of the way from the start of the edge the train left on to it,
    /// and a leg of ``shortestHomeLeg`` or less to it has no home
    /// signal). Only a service (not an empty run)
    /// turning back or ending at the stop, on a line whose runs all run
    /// its whole length and call at every stop: at a through station, or
    /// on a line with expresses or short runs (the Taoyuan Airport MRT),
    /// trains queued worse with it. Decision 890: or on a line whose
    /// runs not running its whole length only take trains out of or into
    /// stations between at the day's edges (``ServiceLine/shortRunsOnlyAtDayEdges``),
    /// at its ends. On Hong Kong's
    /// South Island Line a train leaving Ocean Park held Admiralty's
    /// crossovers for the four minutes it took to get there, and the
    /// trains due out of Admiralty waited behind it; a real railway sets
    /// the route into a station only as the train nears its home signal.
    /// With block sections (the later part) the same: the Lok Ma Chau
    /// spur's 7 km leg has one throat at each end, and a train leaving one
    /// end held the other's for the ten minutes it took to get there, so
    /// the two ends took turns as on a single line.
    func homeLimit(of train: Train, _ envelopes: AuthorityEnvelopes) -> Int64? {
        let length = envelopes.length
        if train.isDeadheading { return pullOutHomeLimit(of: train, envelopes) }
        guard case .travellingToStop(let stop, let cycle)? = train.execution,
              train.timetable[stop].reverses || train.call(after: stop, cycle: cycle) == nil,
              !blockSections || !startedBeyondApproachReach(train, remaining: length),
              let line = lines.first(where: { $0.hasRuns && $0.trains.contains(train.id) }), line.runs.allSatisfy({ $0.passes.isEmpty }),
              line.runs.allSatisfy({ $0.isWhole(of: line) })
                  || (line.stops.first == train.timetable[stop].station || line.stops.last == train.timetable[stop].station) && line.shortRunsOnlyAtDayEdges
        else { return nil }
        // With block sections the fixed kilometre stays (decision 1129:
        // with a third of the leg Hong Kong's South Island Line had 23
        // runs late, not 11).
        if blockSections { return throatLimit(of: envelopes) }
        // Decision 1129: without them the reach is set by how far the train
        // left from its home signal, not by a fixed kilometre.
        guard let limit = throat(of: envelopes) else { return nil }
        let distance = limit + travelledOnLeg(train, upTo: .max)
        guard distance > Self.shortestHomeLeg, limit > Self.homeReach(over: distance) else { return nil }
        return limit
    }

    /// Decision 1249 (KAGOSHIMA-DEPOT-THROAT-LOCK): how far along its
    /// route `train`, an empty run, may hold now, with block sections, or
    /// `nil` when it may hold all of it. An empty run to a station that is
    /// not a depot (a train out of a depot, or one moved to a line's end,
    /// to take a run there), on a line whose runs call at every stop, is
    /// sent to stand there ``LineRun/earliestDispatch`` before its run,
    /// and took its whole way at once when it was free: on the Kagoshima
    /// tram's Route 2 the train out of the depot for Korimoto's 18:48 run
    /// held Korimoto's crossover from 18:38 to 18:43, and the tram that
    /// had turned back there for the 18:41 left at 18:43:42. So it stops
    /// at that station's home signal as a service does: it holds only to
    /// the throat while it is more than the fixed kilometre away
    /// (``throatLimit(of:)``).
    private func pullOutHomeLimit(of train: Train, _ envelopes: AuthorityEnvelopes) -> Int64? {
        guard blockSections, case .travellingToStop(let stop, let cycle)? = train.execution,
              train.call(after: stop, cycle: cycle) == nil,
              let station = station(id: train.timetable[stop].station), !station.isDepot,
              !startedBeyondApproachReach(train, remaining: envelopes.length),
              let line = lines.first(where: { $0.hasRuns && $0.trains.contains(train.id) }), line.runs.allSatisfy({ $0.passes.isEmpty })
        else { return nil }
        return throatLimit(of: envelopes)
    }

    /// The first junction or crossing along `envelopes` within
    /// ``throatReach`` of the stop, when it lies farther than
    /// ``homeReach`` ahead; `nil` otherwise (with block sections, which
    /// keep the fixed kilometre).
    private func throatLimit(of envelopes: AuthorityEnvelopes) -> Int64? {
        guard envelopes.length > Self.homeReach + RailwayNetwork.junctionZone, let limit = throat(of: envelopes), limit > Self.homeReach else { return nil }
        return limit
    }

    /// The first junction or crossing along `envelopes` within
    /// ``throatReach`` of the stop: how far ahead a train must stop to
    /// stand clear of it; `nil` when there is none.
    private func throat(of envelopes: AuthorityEnvelopes) -> Int64? {
        let length = envelopes.length
        let window = length - Self.throatReach
        guard let first = envelopes.ends.firstIndex(where: { $0 > window }) else { return nil }
        var start = first == 0 ? 0 : envelopes.ends[first - 1]
        for index in first..<envelopes.stretches.count {
            defer { start = envelopes.ends[index] }
            let stretch = envelopes.stretches[index]
            if let along = throatPoint(on: stretch, then: index + 1 < envelopes.stretches.count ? envelopes.stretches[index + 1] : nil) {
                let at = start + along
                if at >= window, at < length { return at }
            }
        }
        return nil
    }

    /// How far `train` has come along its current leg, from the start of
    /// the edge it left on, counted no farther than `cap`.
    private func travelledOnLeg(_ train: Train, upTo cap: Int64) -> Int64 {
        guard case .onEdge(let traversal, let offset)? = train.position,
              let edgeLength = network.edge(traversal.edge)?.length else { return 0 }
        var total = traversal.direction == .forward ? offset : edgeLength - offset
        // `edges[cursor - 1]` is the edge `train.position` is already on once
        // `cursor > 0`, so only edges strictly before it were travelled whole.
        for edge in train.movement.edges.prefix(max(0, train.movement.cursor - 1)) {
            if total > cap { break }
            total += network.edge(edge)?.length ?? 0
        }
        return total
    }

    /// Whether `train`'s current leg started farther than ``approachReach``
    /// from its stop: such a leg uses decision 294's ``approachHold`` while
    /// beyond ``approachReach`` and takes all its route once within it, not
    /// decision 849's ``homeLimit(of:_:)``.
    private func startedBeyondApproachReach(_ train: Train, remaining: Int64) -> Bool {
        guard case .onEdge? = train.position else { return false }
        return remaining + travelledOnLeg(train, upTo: Self.approachReach - remaining) > Self.approachReach
    }

    /// The farthest a train may go along `stretch` (from its start, the way
    /// it is travelled) without fouling a junction or crossing on it: short
    /// of the first span of it that fouls another edge's (see
    /// ``RailwayNetwork/foulingSpans``), or ``RailwayNetwork/junctionZone``
    /// short of its end where that is a node it fouls, its edge's or
    /// `next`'s fouling end (see ``isFoulingEnd(of:at:)``); `nil` when it
    /// fouls neither.
    private func throatPoint(on stretch: TrackStretch, then next: TrackStretch?) -> Int64? {
        guard let edge = network.ends(ofEdge: stretch.traversal.edge) else { return nil }
        let forward = stretch.traversal.direction == .forward
        var point: Int64?
        if !network.foulingSpans.isEmpty {
            for span in network.spans(of: stretch.traversal.edge, length: edge.length) where network.foulingSpans[span] != nil {
                // The span the way the train travels it.
                let (low, high) = forward ? (span.start, span.end) : (edge.length - span.end, edge.length - span.start)
                guard high > stretch.from, low <= stretch.to else { continue }
                let along = max(low, stretch.from) - stretch.from - 1
                point = min(point ?? .max, along)
            }
        }
        if stretch.to == edge.length {
            let node = forward ? edge.to : edge.from
            if isFoulingEnd(of: stretch.traversal.edge, at: node) || next.map({ isFoulingEnd(of: $0.traversal.edge, at: node) }) == true {
                point = min(point ?? .max, stretch.to - stretch.from - RailwayNetwork.junctionZone)
            }
        }
        return point
    }

    /// Decision 849: whether `train` holds its route as far as its approach
    /// limit lets it (see ``approachLimit(of:_:memo:)``) and so waits for
    /// nothing but its nearing its stop: a train another may follow, as
    /// it would one holding its whole route. Decision 1822: a high-speed
    /// line's train with single track ahead claims all its way, so only one
    /// at its home signal is: another let go behind it would stand in the
    /// way of the trains it waits for itself.
    func holdsToItsApproach(_ train: Train, memo: inout PathMemo) -> Bool {
        guard !blockSections, let (left, envelopes) = authority(of: train) else { return false }
        guard longLegLimit(of: train, envelopes, memo: &memo) != nil else { return approachLimit(of: train, holding: left, envelopes, memo: &memo) != nil }
        return !singleTrackAhead(envelopes, memo: &memo) || homeLimitHeld(by: train, holding: left, envelopes) != nil
    }

    /// Decision 849: what `train`, holding `authority` short of its route's
    /// end, claims without block sections (decision 56, point 6): its route
    /// envelope, for which this is `nil`; a train held at its home signal (see
    /// ``homeLimit(of:_:)``) only its route as far as that and the berth
    /// it will stand at, so the trains leaving the station may cross the
    /// throat ahead of it but not take its berth.
    func claimCover(of train: Train, _ authority: (left: Int64, envelopes: AuthorityEnvelopes), memo: inout PathMemo) -> TrackCover? {
        // Decision 1822: a high-speed line's long leg asked here is one over
        // single track (see ``claimLimit(of:_:memo:)``), claimed as if no
        // ``longLegLimit(of:_:memo:)`` bound it.
        let limit = longLegLimit(of: train, authority.envelopes, memo: &memo) == nil
            ? approachLimit(of: train, holding: authority.left, authority.envelopes, memo: &memo)
            : homeLimitHeld(by: train, holding: authority.left, authority.envelopes)
        if let limit {
            return cover(of: approachStretches(of: train, authority.envelopes, to: limit) + bodyStretches(of: arrived(train)))
        }
        // Decision 1071: without block sections, a deadhead train following
        // another into a depot does not lock the terminus and depot throat
        // kilometres ahead while it is still far off. Decision 1145: how
        // far is a third of its leg, a kilometre at most
        // (``homeReach(over:)``), so an empty tram two kilometres from its
        // depot, queued behind service trams, does not hold the depot's
        // turnouts against one coming from the other side. Decision 1156:
        // not on a line with runs that pass stations
        // (``runsPassStations(on:)``).
        if !blockSections, train.isDeadheading, case .travellingToStop(let stop, _)? = train.execution,
           station(id: train.timetable[stop].station)?.isDepot == true, !runsPassStations(on: train),
           let limit = throat(of: authority.envelopes), limit > Self.homeReach(over: limit + travelledOnLeg(train, upTo: .max)) {
            return cover(of: approachStretches(of: train, authority.envelopes, to: limit) + bodyStretches(of: arrived(train)))
        }
        return nil
    }

    // MARK: - High-speed long legs without block sections (decision 1822)

    /// Decision 1822: how far along its route `train` may hold it now, and
    /// claim it when it follows others, without block sections: a service
    /// of a high-speed line with runs, its stop more than ``approachReach``
    /// away, to the last block boundary within that reach. `nil` for any
    /// other train, which holds and claims its route as before.
    ///
    /// A follower claimed all its leg (decision 56, point 6), and a leg of
    /// a high-speed line is 30 to 100 km: a set leaving Kumamoto behind
    /// another locked Hakata's throat for the half hour it took to get
    /// there, and the sets due out of Hakata missed their runs.
    ///
    /// High-speed lines are always dispatched as long ones
    /// (``DispatchTier/long``). The other long ones keep the whole claim:
    /// with this one the Pingtung Line sent more of its runs but stood
    /// deadlocked for more minutes of the day (decision 1822).
    ///
    /// Decision 1911: and so is a train of a line whose trains run far apart
    /// (``isSpreadOut(_:memo:)``) with no single track between its stops
    /// (``singleHops(of:memo:)``). A
    /// North-Link express out of Su'ao New claimed the way to Hualien for
    /// the hour it took, and the trains due onto it at the stations
    /// between waited. The Pingtung Line, single at its far end, keeps the
    /// whole claim still.
    func longLegLimit(of train: Train, _ envelopes: AuthorityEnvelopes, memo: inout PathMemo) -> Int64? {
        guard !blockSections, envelopes.length > Self.approachReach, envelopes.length < .max, case .travellingToStop? = train.execution,
              let line = lines.first(where: { $0.hasRuns && $0.trains.contains(train.id) }),
              line.isHighSpeed || isSpreadOut(line, memo: &memo) && !singleHops(of: line, memo: &memo).contains(true)
        else { return nil }
        let limit = blockBoundary(envelopes, atOrBefore: Self.approachReach)
        return limit >= 1 ? limit : nil
    }

    /// Decision 1822: how far along its route `train`, holding `authority`
    /// short of its end, claims it: as far as ``longLegLimit(of:_:memo:)``, or
    /// what it holds already when that is more. `nil` for a train that
    /// limit does not bind, and with single track ahead, where the whole
    /// claim is what keeps trains from meeting head-on: these claim as
    /// ``claimCover(of:_:memo:)`` says.
    func claimLimit(of train: Train, _ authority: (left: Int64, envelopes: AuthorityEnvelopes), memo: inout PathMemo) -> Int64? {
        guard let limit = longLegLimit(of: train, authority.envelopes, memo: &memo), !singleTrackAhead(authority.envelopes, memo: &memo) else { return nil }
        return max(limit, authority.left)
    }

    /// ``homeLimit(of:_:)`` of `train` when it holds its route that far.
    func homeLimitHeld(by train: Train, holding held: Int64, _ envelopes: AuthorityEnvelopes) -> Int64? {
        homeLimit(of: train, envelopes).flatMap { held >= $0 ? $0 : nil }
    }

    /// Whether `envelopes`' route runs over single track in one piece of
    /// ``DispatchTier/singleStretch`` or more: a terminal's own tracks are
    /// single too, and shorter. Asked where a memo keeps the single track:
    /// working that out at every step took the first minute after an edit
    /// of the track a second longer.
    func singleTrackAhead(_ envelopes: AuthorityEnvelopes, memo: inout PathMemo) -> Bool {
        let singles = singleTrack(memo: &memo)
        guard !singles.isEmpty else { return false }
        var piece: Int64 = 0
        for stretch in envelopes.stretches {
            piece = singles.contains(stretch.traversal.edge) ? piece + stretch.to - stretch.from : 0
            if piece >= DispatchTier.singleStretch { return true }
        }
        return false
    }
}

extension GameWorld {
    /// Decision 1156: whether `train` is of a line with runs, some of which
    /// pass stations (decision 605: expresses). There an empty train on
    /// its way to a depot keeps its claim of the depot's throat from
    /// wherever it is, as before decision 1071, as a service of such a
    /// line has no home signal (``homeLimit(of:_:)``, decision 849): the
    /// trains out of the depot are due at stations all along the line
    /// between expresses, and one let out ahead of the empty train takes
    /// the run and the path the timetable gave to another. On the Yilan
    /// Line the day went from 39 runs not sent, 14 late out of a depot and
    /// a peak gap of 29 minutes to 42, 18 and 45 with decision 1071.
    func runsPassStations(on train: Train) -> Bool {
        lines.first { $0.hasRuns && $0.trains.contains(train.id) }?.runs.contains { !$0.passes.isEmpty } ?? false
    }
}

extension LineRun {
    /// Decision 849: whether it runs the whole of `line`, end to end.
    func isWhole(of line: ServiceLine) -> Bool {
        way == nil && min(from, to) == 0 && max(from, to) == line.stops.count - 1
    }
}

extension ServiceLine {
    /// Decision 890 (FUKUOKA-LATE): whether every run of it that does not
    /// run its whole length (none on a ring) only takes a train out of a
    /// station between its ends before the first whole run the same way
    /// calls there, or into one after the last: a train standing there
    /// overnight sent out in the morning, or brought in at night (the
    /// positioning runs of a line with no depot, Fukuoka's Kuko and
    /// Nanakuma Lines), never a short run turning back there in the day
    /// (the Taoyuan Airport MRT's, whose trains queued worse under the
    /// home signal, decision 849). Each way's first and last whole run
    /// stand for all: its runs call at every stop (the caller asks that
    /// first), so none overtakes another.
    var shortRunsOnlyAtDayEdges: Bool {
        let last = stops.count - 1
        guard last >= 2 else { return false }
        // The first and last whole run each way: `true` up the line.
        var first: [Bool: LineRun] = [:], final: [Bool: LineRun] = [:]
        for run in runs where run.way == nil && run.isWhole(of: self) && run.times.count == stops.count {
            let up = run.from < run.to
            if first[up].map({ run.times[0].departure < $0.times[0].departure }) ?? true { first[up] = run }
            if final[up].map({ run.times[0].departure > $0.times[0].departure }) ?? true { final[up] = run }
        }
        // When `run`, whole, calls at stop `stop`.
        func call(_ run: LineRun, at stop: Int) -> LineRunTime {
            run.times[run.from < run.to ? stop : last - stop]
        }
        return runs.allSatisfy { run in
            guard !run.isWhole(of: self) else { return true }
            guard run.way == nil, run.from != run.to, let earliest = first[run.from < run.to], let latest = final[run.from < run.to],
                  let leaving = run.times.first, let arriving = run.times.last else { return false }
            let outOk = run.from == 0 || run.from == last || leaving.departure <= call(earliest, at: run.from).departure
            let inOk = run.to == 0 || run.to == last || arriving.arrival >= call(latest, at: run.to).arrival
            return outOk && inOk
        }
    }
}
