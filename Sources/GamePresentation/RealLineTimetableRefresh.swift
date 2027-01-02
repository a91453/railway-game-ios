import GameCore

// Decision 1761: a line bought with an older timetable, given the latest
// one. A purchase writes the real line's runs into the world
// (``GameWorld/setLineRuns(_:to:)``), and from then on the game reads
// them from the save, not from the app's data: a line bought before a
// timetable was corrected (Kansai's, decisions 1693, 1711, 1723 and 1746)
// keeps the runs it was bought with. A save is never changed when it is
// read (decision 315), so, as a missing depot is offered (decision 557)
// and a rebuild as real (decision 605), the line's panel offers the
// latest timetable and the player decides.
//
// Nothing is laid or taken up: the line's track, stations, platforms,
// depots and trains stay as they are. The line's runs are replaced with
// the runs a line bought now gets (the app's data for it, less the runs a
// through service of the company's has taken over), and the trains the
// latest timetable stands overnight that the line does not have are
// bought and stood where it starts the day with them. It is offered only
// where the line still is the real line stop for stop, the world itself
// says which of the timetable's runs the purchase kept, and GameCore
// takes the runs; anywhere else the line keeps its runs and the panel
// shows nothing.

/// A bought line's runs replaced with the latest timetable's (decision
/// 1761), with ``GameWorld``'s commands. It holds every run and every
/// train bought, so the command log replays it without the real data
/// (decision 193).
public struct RealLineTimetableRefresh: Hashable, Sendable, Codable {
    /// The line whose runs change.
    public let line: LineID
    /// The real line's name in the app's data (`sanyoshinkansen:SYK`).
    public let realLine: String
    /// The line's runs from then on, in its stops' order.
    let runs: [LineRun]
    /// The trains bought with it, where the latest timetable stands more
    /// overnight than the line has; `nil` for none.
    var newTrains: NewTrains? = nil

    /// The trains a refresh buys, each like the line's own
    /// (``Train/type``, ``Train/cars``, ``Train/performance``), standing
    /// at ``Berth``s.
    struct NewTrains: Hashable, Sendable, Codable {
        let type: TrainType?
        let cars: Int
        let performance: TrainPerformance
        let berths: [Berth]
    }

    /// Where a train bought stands: its front `offset` along track edge
    /// `edge` (by number), facing along it or back.
    struct Berth: Hashable, Sendable, Codable {
        let name: String
        let edge: Int
        let offset: Int64
        let forward: Bool
    }
}

/// The latest timetable of a bought line (decision 1761), as its line
/// runs it: what the panel's button is shown by and a refresh starts from.
struct RealLineTimetableLatest: Sendable {
    /// The real line's name in the app's data.
    let realLine: String
    /// The timetable's entry in the app's data (`metro_runs.json`'s, by
    /// the name ``RealLineRuns/metroLines(data:)`` gives it).
    let entry: String
    /// Its runs in the line's stops' order, without those a through
    /// service of the company's has taken over.
    let runs: [LineRun]
    /// Of them, the runs that carry no riders (decision 605).
    let positioning: Set<RealLineRunKey>
    /// The sets it stands overnight at each of the line's stops, by the
    /// stop's place in the line.
    let overnight: [Int: Int]
    /// Whether the line runs exactly these.
    let isUpToDate: Bool
}

/// What the line panel's "update to the latest timetable" card shows
/// (decision 1761).
public struct RealLineTimetableRefreshOffer: Sendable {
    public let line: LineID
    public let lineName: String
    /// What the refresh takes, or `nil` with ``problem`` saying why it
    /// cannot be done.
    public let refresh: RealLineTimetableRefresh?
    /// What the trains bought with it cost; zero where it buys none.
    public let price: Money
    /// The trains the latest timetable needs that have nowhere to stand.
    public let unplaced: Int
    public let problem: String?
    /// Whether a run of the line is due or under way: its timetable
    /// changes only once the day's last train is in.
    public let waitsForTheLastTrain: Bool

    /// How many trains are bought with it.
    public var newTrains: Int { refresh?.newTrains?.berths.count ?? 0 }

    /// Whether the card's button updates it now, with `balance` in hand.
    public func canRefresh(balance: Money) -> Bool {
        refresh != nil && !waitsForTheLastTrain && shortfallText(balance: balance, in: .english) == nil
    }

    /// The button on the line's panel.
    public static func buttonTitle(in language: DisplayLanguage) -> String {
        language.text("Update to the latest timetable", "更新至最新時刻表")
    }

    /// The dialog's title.
    public static func questionText(in language: DisplayLanguage) -> String {
        language.text("Update this line's timetable?", "更新這條線的時刻表？")
    }

    /// The dialog's button: free, or what its trains cost.
    public func confirmTitle(in language: DisplayLanguage) -> String {
        newTrains > 0 ? language.text("Update for \(price.moneyText)", "更新（\(price.moneyText)）") : language.text("Update for free", "免費更新")
    }

    /// The card's text: what changes and what stays; or why it cannot be
    /// done.
    public func summaryText(in language: DisplayLanguage) -> String {
        if let problem { return problem }
        var text = language.text(
            "This line still runs the timetable it was bought with. Updated, it runs the latest one. Its track, stations and trains stay as they are.",
            "這條線還在跑買下時的時刻表。更新後改照最新的時刻表行駛，軌道、車站和現有的列車都不變。"
        )
        if newTrains > 0 {
            text += language.text(
                " The latest timetable needs \(newTrains) more trains: they are bought with it, for \(price.moneyText).",
                "最新的時刻表還要 \(newTrains) 列車，會一起買下，\(price.moneyText)。"
            )
        }
        if unplaced > 0 {
            text += language.text(
                " \(unplaced) more of its trains have nowhere to stand now, so some trains may run late.",
                "另外有 \(unplaced) 列車現在沒有地方停，部分班次可能會晚。"
            )
        }
        if waitsForTheLastTrain {
            text += language.text(
                " Update it after the day's last train is in.",
                "請在今天末班車收班後更新。"
            )
        }
        return text
    }

    /// Why the company cannot pay for it now, or `nil`.
    public func shortfallText(balance: Money, in language: DisplayLanguage) -> String? {
        guard price > .zero, balance < price else { return nil }
        return language.text(
            "Not enough money: it costs \(price.moneyText).",
            "資金不足：需要 \(price.moneyText)。"
        )
    }
}

extension GameSession {
    /// Whether line `id` runs an older timetable than the app's data has
    /// for it and can be given the latest (decision 1761): the panel's
    /// button shows for it. Cheap: kept until a command or the real data
    /// changes, and nothing is priced.
    public func refreshesRealTimetable(_ id: LineID) -> Bool {
        latestRealTimetable(of: id).map { !$0.isUpToDate } ?? false
    }

    /// The latest timetable of line `id` as it runs it, or `nil` for a
    /// line not bought, off a real-world map, or one whose latest
    /// timetable the world cannot tell (``RealLineTimetableRefresh/latest(of:in:railways:)``).
    func latestRealTimetable(of id: LineID) -> RealLineTimetableLatest? {
        let key = [commandRevision, railwaysRevision]
        if timetableRefreshMemo.key != key { timetableRefreshMemo = (key, [:]) }
        if let kept = timetableRefreshMemo.lines[id] { return kept }
        let latest = RealLineTimetableRefresh.latest(of: id, in: world, railways: railways)
        timetableRefreshMemo.lines[id] = .some(latest)
        return latest
    }

    /// The selected line's refresh (decision 1761), worked out and
    /// priced; `nil` when it has nothing to update.
    public var selectedLineTimetableRefreshOffer: RealLineTimetableRefreshOffer? {
        guard let line = selectedLine else { return nil }
        return timetableRefreshOffer(for: line.id)
    }

    /// Line `id`'s refresh, tried on a copy of the world and priced, or
    /// `nil` for a line that runs the latest timetable or has none.
    public func timetableRefreshOffer(for id: LineID) -> RealLineTimetableRefreshOffer? {
        guard let latest = latestRealTimetable(of: id), !latest.isUpToDate, let line = world.line(id: id) else { return nil }
        let waits = !RealLineDepotAddition.isAtRest(line, runs: latest.runs, positioning: latest.positioning, in: world)
        // GameCore's answer and the price, on a funded copy, with the
        // line's trains at rest: the runs are set only while none is out.
        var probe = world.pricingCopy()
        if waits { probe = RealLineDepotAddition.atRest(probe, line: id) }
        let (newTrains, unplaced) = RealLineTimetableRefresh.newTrains(for: line, latest: latest, in: probe, language: language)
        let refresh = RealLineTimetableRefresh(line: id, realLine: latest.realLine, runs: latest.runs, newTrains: newTrains)
        let opening = probe.economy.balance
        do throws(GameError) {
            try Self.build(refresh, in: &probe)
            return RealLineTimetableRefreshOffer(
                line: id, lineName: line.name, refresh: refresh, price: opening - probe.economy.balance, unplaced: unplaced, problem: nil,
                waitsForTheLastTrain: waits
            )
        } catch {
            return RealLineTimetableRefreshOffer(
                line: id, lineName: line.name, refresh: nil, price: .zero, unplaced: 0,
                problem: language.text("The timetable cannot be updated: ", "時刻表更新不了：") + error.playerMessage(in: language),
                waitsForTheLastTrain: false
            )
        }
    }

    /// Gives the line of `offer` the latest timetable (decision 1761),
    /// paying for the trains it buys. `false`, with the message saying
    /// why, where it cannot be.
    ///
    /// The offer is taken again from the world as it is now, as a depot's
    /// is (``addRealDepot(_:)``): once the first train is due it waits for
    /// the last one, and where the refresh is no longer what the card
    /// said, the player is asked to look again.
    @discardableResult
    public func refreshRealTimetable(_ offer: RealLineTimetableRefreshOffer) -> Bool {
        let current = timetableRefreshOffer(for: offer.line)
        guard let current, let refresh = current.refresh, !current.waitsForTheLastTrain, refresh == offer.refresh else {
            let changed = current?.problem == nil && current?.waitsForTheLastTrain == false && offer.refresh != nil
            message = StatusMessage(
                kind: .failure,
                text: changed
                    ? language.text(
                        "The line has changed since the card opened: open it again.",
                        "這條線在打開後變了，請重新打開。"
                    )
                    : current.map { $0.problem ?? $0.summaryText(in: language) }
                    ?? language.text("This line already runs the latest timetable.", "這條線已經是最新的時刻表。")
            )
            return false
        }
        let name = offer.lineName
        return perform(.refreshRealLineTimetable(refresh)) { _, _, _ in
            language.text(
                "Updated: \(name) runs the latest timetable from now on.",
                "已更新：\(name)從現在起照最新的時刻表行駛。"
            )
        } != nil
    }

    /// Builds `refresh` in `world`: the line's runs set, its trains still
    /// out taken off their runs and put back (as a depot added does,
    /// ``RealLineLaying/build(_:in:buyingTiles:)``), then the trains
    /// bought, each stood at its berth and put on the line; all of it or,
    /// throwing, none.
    static func build(_ refresh: RealLineTimetableRefresh, in world: inout GameWorld) throws(GameError) {
        try world.editTrackAsOne { (world: inout GameWorld) throws(GameError) in
            guard let line = world.line(id: refresh.line) else { throw .unknownLine(refresh.line) }
            // A train still on a run this late is stuck: taken off its
            // run and put back on the line, it waits for the new
            // timetable like the others.
            var lifted: [(TrainID, Int?)] = []
            for id in line.trains where world.train(id: id)?.execution != nil {
                lifted.append((id, world.assignedPattern(of: id)))
            }
            try world.unassignTrains(lifted.map(\.0))
            for (id, _) in lifted {
                try world.stopTrainService(id)
            }
            try world.setLineRuns(line.id, to: refresh.runs)
            for (id, pattern) in lifted {
                try world.assignTrain(id, to: line.id, pattern: pattern)
            }
            guard let trains = refresh.newTrains, !trains.berths.isEmpty else { return }
            for berth in trains.berths {
                let train: TrainID
                if let type = trains.type {
                    train = try world.purchaseTrain(named: berth.name, as: type).id
                } else {
                    train = try world.purchaseTrain(named: berth.name).id
                }
                try world.setTrainCars(train, to: trains.cars)
                try world.setTrainPerformance(train, to: trains.performance)
                try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: .edge(berth.edge), direction: berth.forward ? .forward : .backward), offset: berth.offset))
                try world.setTrainContinuation(train, along: [], stoppingAt: berth.offset)
                try world.setTrainMovementRate(train, to: 512)
                try world.assignTrain(train, to: line.id)
            }
            guard let service = world.line(id: line.id)?.trainsInService else { return }
            let added = trains.berths.count
            try world.setLineTrainsInService(line.id, to: TrainsInService(
                peak: min(service.peak + added, TrainsInService.maximum), offPeak: min(service.offPeak + added, TrainsInService.maximum),
                low: min(service.low + added, TrainsInService.maximum)
            ))
        }
    }
}

extension RealLineTimetableRefresh {
    /// How near the real station a stop of the line stands to be it: the
    /// reach a purchase joins a station of the company's within
    /// (``RealLineAcquisition/junctionReach``).
    static let stationReach = RealLineAcquisition.junctionReach
    /// How near a real yard a depot of the line stands to be that one.
    static let yardReach = 1_500 * RealLineAcquisition.metre

    /// The site's system and the line of a real line bought as `realLine`
    /// (``RealBranchLine/id``): `trtc:BR` is `mrt`'s `BR`.
    static func site(ofRealLine realLine: String) -> (system: String, network: String)? {
        let parts = realLine.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "tra": return (RealBranchLine.tra, parts[1])
        case "trtc": return ("mrt", parts[1])
        case "afr": return (RealBranchLine.afr, parts[1])
        default: return (parts[0], parts[1])
        }
    }

    /// The timetables the app's data has for the real line `realLine`, by
    /// their names there: its whole line's, and those of it from where it
    /// parts from another line, as far as an older map holds it and
    /// through another's track (`after`, `to`, `through`); a ring's from
    /// each of its stops and either way round (``RealLineLaying/turned(_:)``),
    /// as a purchase lays it from past its seam and turns it where its
    /// depot is on that side.
    static func entries(of realLine: String, in railways: RealRailways) -> [(name: String, real: RealLineRuns)] {
        guard let site = site(ofRealLine: realLine) else { return [] }
        if site.system == RealBranchLine.tra {
            return railways.branchRuns[site.network].map { [(site.network, $0)] } ?? []
        }
        let names = railways.metroRuns.keys.filter { $0 == realLine || $0.hasPrefix(realLine + " ") }.sorted()
        return names.flatMap { name -> [(name: String, real: RealLineRuns)] in
            guard let real = railways.metroRuns[name] else { return [] }
            guard real.ring else { return [(name, real)] }
            return [real, RealLineLaying.turned(real)].flatMap { round in
                round.stops.indices.map { first in
                    var from = round
                    from.stops = Array(round.stops[first...] + round.stops[..<first])
                    return (name, from)
                }
            }
        }
    }

    /// Whether `line` still is the real line of `real` stop for stop: as
    /// many stops, each standing where the real station of that place in
    /// the timetable is (the line's stops run the other way, as a
    /// purchase makes them, ``RealLineLaying/build(_:in:recording:)``).
    static func stands(
        _ line: ServiceLine, on real: RealLineRuns, system: String, network: String, in world: GameWorld, railways: RealRailways, frame: RealWorldFrame
    ) -> Bool {
        guard real.stops.count == line.stops.count, real.stops.count > 1 else { return false }
        let own = railways.stops["\(system)|\(network)"] ?? []
        let last = line.stops.count - 1
        for (index, name) in real.stops.enumerated() {
            guard let station = world.station(id: line.stops[last - index]) else { return false }
            let point = own.first { $0.chinese == name }.map { WorldVector(frame.worldPosition(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)) }
                ?? RealLineLaying.realPoint(of: name, system: system, railways: railways, frame: frame)
            guard let point, (WorldVector(station.location) - point).length < stationReach else { return false }
        }
        return true
    }

    /// The runs of `real` as a line bought with it runs them, in its
    /// stops' order: every run, and those a purchase with a depot keeps
    /// (decision 479: with the depot, its own empty runs take the trains
    /// in and out, not the timetable's; decision 1643 keeps the Pingtung
    /// Line's timed transfers, KAGOSHIMA-REALISTIC-2 the Kagoshima tram's
    /// Route 2's away from its ends), with the runs of each that carry no
    /// riders.
    static func variants(of real: RealLineRuns, entry: String, realLine: String)
        -> (all: [LineRun], kept: [LineRun], positioning: Set<RealLineRunKey>)
    {
        let all = real.runs.map { $0.lineRun(stops: real.stops, reversed: true) }
        let empty = real.runs.map { $0.positioning || $0.train == "回送" }
        let awayFromEnds = entry.hasPrefix("kagoshimatram:2 after ")
        let kept = real.runs.indices.filter { index in
            let run = real.runs[index]
            return !empty[index]
                || realLine == RealBranchLine.pingtungLine && run.kind == "調度回送"
                || awayFromEnds && [real.stops.first, real.stops.last].contains(run.calls.first?.station)
        }.map { all[$0] }
        return (all, kept, Set(zip(empty, all).filter(\.0).map { RealLineRunKey($0.1) }))
    }

    /// `runs` (a line's, bought as `realLine`, whose stops are those of
    /// `real` the other way) without those a through service the company
    /// runs has taken over: the Sanyo Shinkansen's on Kansai's map that
    /// the Nozomi and Hikari run (decision 1301,
    /// ``KansaiShinkansenThroughRuns/replacedSanyoRuns(of:shinKobe:shinOsaka:)``).
    static func withoutRunsTakenOver(_ runs: [LineRun], realLine: String, real: RealLineRuns, in world: GameWorld) -> [LineRun] {
        guard realLine == KansaiShinkansenThroughRuns.sanyoRealLine,
              world.acquisition(of: KansaiShinkansenThroughRuns.realLineID)?.line != nil,
              let kobe = real.stops.firstIndex(of: "新神戶"), let osaka = real.stops.firstIndex(of: "新大阪") else { return runs }
        let last = real.stops.count - 1
        let shinKobe = last - kobe, shinOsaka = last - osaka
        let east = Set(KansaiShinkansenThroughRuns.eastTakenDepartures), west = Set(KansaiShinkansenThroughRuns.westTakenDepartures)
        return runs.filter { run in
            guard run.way == nil, let first = run.times.first else { return true }
            if run.from == shinKobe, run.to == shinOsaka, east.contains(first.departure) { return false }
            if run.from == shinOsaka, run.to == shinKobe, west.contains(first.departure) { return false }
            return true
        }
    }

    /// `runs` (those of `line`, bought as `realLine`, from the timetable
    /// `real`) without the runs that start or end where a line of the
    /// company's leaves this one's track to the right, where the line
    /// runs none now: a purchase of the leaving line takes them off
    /// (decision 1255, ``RealLineLaying/runsTurning(at:of:)``), and the
    /// line bought after it keeps them.
    static func withoutRunsTurning(_ runs: [LineRun], of line: ServiceLine, realLine: String, real: RealLineRuns, in world: GameWorld) -> [LineRun] {
        var runs = runs
        let last = real.stops.count - 1
        for rail in RealBranchLine.urbanLines + RealBranchLine.overseasLines where rail.shares == realLine {
            let id = "\(RealBranchLine.dataSystem(of: rail.system)):\(rail.network)"
            // The Kansai Airport Line takes none off (decision 2386).
            guard RealBranchLine.leavesToTheRight(realLine: id), id != "jrwest:S", world.acquisition(of: id)?.line != nil,
                  let name = RealBranchLine.leavesAt(system: rail.system, network: rail.network), let index = real.stops.firstIndex(of: name) else { continue }
            let junction = last - index
            func turns(_ run: LineRun) -> Bool { run.from != run.to && (run.from == junction || run.to == junction) }
            guard !line.runs.contains(where: turns) else { continue }
            let kept = runs.filter { !turns($0) }
            if !kept.isEmpty { runs = kept }
        }
        return runs
    }

    /// Whether another line of the company's has taken runs of the line
    /// bought as `realLine` over in a way the world does not tell again:
    /// the Kyushu Shinkansen's that the Mizuho and Sakura run (decision
    /// 1126, which makes the through runs out of them). Its timetable is
    /// not offered.
    static func hasRunsTakenOverUntold(_ realLine: String, in world: GameWorld) -> Bool {
        realLine.hasPrefix("kyushushinkansen:") && world.acquisition(of: ShinkansenThroughRuns.realLineID) != nil
    }

    /// Whether a line bought as `realLine` whose timetable is `entry`
    /// keeps the timetable's runs that carry no riders, as the purchase
    /// decides it (``RealLineLaying``'s `lineRuns`), told from the world:
    /// a line with no depot keeps them, so its day ends where it began;
    /// one that runs on over the track of another line of the company's
    /// keeps them (SHALUN-ONE-ISLAND); one with a depot past an end keeps
    /// them (decision 489), one whose depots all stand beside it does not
    /// (decision 479). `nil` where the world does not say: a depot of the
    /// line's that is none of the real ones.
    static func keepsEmptyRuns(_ line: ServiceLine, realLine: String, entry: String, in world: GameWorld, frame: RealWorldFrame) -> Bool? {
        if line.depots.isEmpty { return true }
        if runsOnAnothersTrack(line, realLine: realLine, in: world) {
            // Decision 1333: the Kintetsu line, staged at Osaka-Namba
            // with its own depot at Saidaiji, runs none of them.
            return realLine != "kintetsu:A"
        }
        let runsID = entry.contains(" to ") ? entry : realLine
        let sites = (RealLineDepotSite.all + RealLineDepotSite.onRealTracks).filter { $0.line == runsID }
        var pastAnEnd = false
        for depot in line.depots {
            guard let station = world.station(id: depot) else { return nil }
            let at = WorldVector(station.location)
            func distance(_ site: RealLineDepotSite) -> Double {
                let start = WorldVector(frame.worldPosition(latitude: site.yard.start.latitude, longitude: site.yard.start.longitude))
                let end = WorldVector(frame.worldPosition(latitude: site.yard.end.latitude, longitude: site.yard.end.longitude))
                return min((at - start).length, (at - end).length, (at - (start + end) * 0.5).length)
            }
            guard let site = sites.min(by: { distance($0) < distance($1) }), distance(site) < yardReach else { return nil }
            if site.beyond != nil { pastAnEnd = true }
        }
        return pastAnEnd
    }

    /// Whether `line`, bought as `realLine`, runs on over the track of
    /// the line it is sold after (``RealBranchLine``'s `shares`), which
    /// the company bought: the first of its stops are that line's own
    /// stations, more than the one it leaves it at.
    static func runsOnAnothersTrack(_ line: ServiceLine, realLine: String, in world: GameWorld) -> Bool {
        guard let host = (RealBranchLine.urbanLines + RealBranchLine.overseasLines).first(where: {
            "\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)" == realLine
        })?.shares, let theirs = world.acquisition(of: host)?.line.flatMap({ world.line(id: $0) }) else { return false }
        return Set(line.stops).intersection(theirs.stops).count > 1
    }

    /// The latest timetable of line `id` as it runs it (decision 1761),
    /// or `nil` where there is none to offer: off a real-world map or
    /// before the real railways are read in, for a line not bought or
    /// with no runs, one that no longer is the real line stop for stop,
    /// one whose runs another line took over in a way the world does not
    /// tell (``hasRunsTakenOverUntold(_:in:)``), and one whose purchase's
    /// choice of runs the world does not tell (``keepsEmptyRuns(_:realLine:entry:in:frame:)``).
    static func latest(of id: LineID, in world: GameWorld, railways: RealRailways?) -> RealLineTimetableLatest? {
        guard let railways, let frame = RealWorldFrame(world: world), let line = world.line(id: id), !line.runs.isEmpty,
              let bought = world.acquisitions.first(where: { $0.line == id }), bought.kind == .railway,
              let site = site(ofRealLine: bought.realLine), !hasRunsTakenOverUntold(bought.realLine, in: world) else { return nil }
        let realLine = bought.realLine
        // Decision 2416: a Hanwa Line bought before its passing loops keeps
        // the timetable it has, and so does a Haruka on its own track: given
        // the one for that line's, five of its trains stood in each other's
        // way from six in the morning all day.
        guard RealLineLaying.standsAside(on: realLine, in: world), !RealLineLaying.hasItsOwnHineno(realLine, in: world) else { return nil }
        // Decision 2549: and a line bought before its fast trains' own tracks
        // (or laid without them, ``RealLineLaying/laysExpressPairs``): their
        // runs have no track there to pass the stopping trains on.
        guard QuadTrackSpec.declared(of: realLine) == nil || line.runs.contains(where: { $0.lane == .express }) else { return nil }
        let standing = entries(of: realLine, in: railways).filter {
            stands(line, on: $0.real, system: site.system, network: site.network, in: world, railways: railways, frame: frame)
        }
        guard !standing.isEmpty else { return nil }
        func counted(_ runs: [LineRun]) -> [LineRun: Int] { runs.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
        let has = counted(line.runs)
        func latest(_ entry: (name: String, real: RealLineRuns), runs: [LineRun], positioning: Set<RealLineRunKey>, upToDate: Bool) -> RealLineTimetableLatest {
            let last = entry.real.stops.count - 1
            var overnight: [Int: Int] = [:]
            for (name, count) in entry.real.overnight where count > 0 {
                if let index = entry.real.stops.firstIndex(of: name) { overnight[last - index] = count }
            }
            return RealLineTimetableLatest(
                realLine: realLine, entry: entry.name, runs: runs, positioning: positioning, overnight: overnight, isUpToDate: upToDate
            )
        }
        // The line runs one of them already: nothing to offer.
        var choices: [(entry: (name: String, real: RealLineRuns), all: [LineRun], kept: [LineRun], positioning: Set<RealLineRunKey>)] = []
        for entry in standing {
            let made = variants(of: entry.real, entry: entry.name, realLine: realLine)
            func asRun(_ runs: [LineRun]) -> [LineRun] {
                withoutRunsTurning(withoutRunsTakenOver(runs, realLine: realLine, real: entry.real, in: world), of: line, realLine: realLine, real: entry.real, in: world)
            }
            let all = asRun(made.all), kept = asRun(made.kept)
            for runs in [all, kept] where counted(runs) == has {
                return latest(entry, runs: line.runs, positioning: made.positioning, upToDate: true)
            }
            choices.append((entry, all, kept, made.positioning))
        }
        // One timetable only: where the data has two the line could be
        // (its whole line's and one through another's track), the world
        // does not say which it was bought with.
        guard let choice = choices.first, choices.dropFirst().allSatisfy({ counted($0.all) == counted(choice.all) && counted($0.kept) == counted(choice.kept) }) else {
            return nil
        }
        if counted(choice.all) == counted(choice.kept) {
            return latest(choice.entry, runs: choice.all, positioning: choice.positioning, upToDate: false)
        }
        guard let keeps = keepsEmptyRuns(line, realLine: realLine, entry: choice.entry.name, in: world, frame: frame) else { return nil }
        return latest(choice.entry, runs: keeps ? choice.all : choice.kept, positioning: choice.positioning, upToDate: false)
    }

    /// The trains a refresh of `line` to `latest` buys, and how many more
    /// it would need that have nowhere to stand: the sets the latest
    /// timetable stands overnight that the line does not have, each like
    /// the line's own, on a free track of the line's depots, or, for a
    /// line with none, a free platform track of its own at a stop where
    /// the timetable stands more sets overnight than stand there now.
    /// Each berth is one GameCore lets a train stand on, in `world` with
    /// those before it placed. None for a line with no train left, which
    /// has none to buy them like.
    static func newTrains(for line: ServiceLine, latest: RealLineTimetableLatest, in world: GameWorld, language: DisplayLanguage)
        -> (trains: NewTrains?, unplaced: Int)
    {
        let needed = latest.overnight.values.reduce(0, +)
        var short = needed - line.trains.count
        guard short > 0, let own = line.trains.lazy.compactMap(world.train(id:)).first else { return (nil, 0) }
        let length = own.length
        // Where its trains stand now, by station.
        var standing: [StationID: Int] = [:]
        for train in line.trains {
            for station in world.stationsStoppedAt(by: train) { standing[station, default: 0] += 1 }
        }
        let ownTrack = world.acquisition(of: latest.realLine)?.track.map(Set.init)
        func free(_ station: StationID, in world: GameWorld) -> [TrackPlatform] {
            let taken = Set(world.trains.flatMap { other -> [TrackEdgeID] in
                guard case .onEdge(let traversal, _)? = other.position else { return [] }
                return [traversal.edge] + other.trailEdges
            })
            return world.trackPlatforms(of: station).filter { platform in
                !taken.contains(platform.edge) && platform.start + length <= min(platform.end, world.network.edge(platform.edge)?.length ?? 0)
            }
        }
        // The stations to stand them at, each as often as it lacks a set,
        // with the stop it is of the line's, where it starts the day.
        var places: [(station: StationID, stop: Int?)] = []
        if line.depots.isEmpty {
            for index in latest.overnight.keys.sorted() where line.stops.indices.contains(index) {
                let station = line.stops[index]
                let lacks = (latest.overnight[index] ?? 0) - (standing[station] ?? 0)
                if lacks > 0 { places += Array(repeating: (station, index), count: lacks) }
            }
        } else {
            places = line.depots.flatMap { depot in Array(repeating: (depot, nil), count: world.trackPlatforms(of: depot).count) }
        }
        // At a stop between the ends, a train stands where the line's
        // trains coming the way its first run of the day goes stop, facing
        // that way: the platform the line names for the leg in, or, where
        // it names none, any of its own facing the next stop. Turned the
        // other way, or on the other way's track, it is never sent
        // (the Nankai Main Line's 樽井 and 岡田浦, measured).
        func heading(from stop: Int) -> Int? {
            let first = latest.runs.filter { $0.way == nil && $0.from == stop && $0.from != $0.to && !$0.times.isEmpty }
                .min { $0.times[0].departure < $1.times[0].departure }
            return first.map { $0.to > stop ? 1 : -1 }
        }
        func standings(at place: (station: StationID, stop: Int?), in world: GameWorld) -> [(platform: TrackPlatform, forward: Bool)] {
            let open = free(place.station, in: world).filter { place.stop == nil || ownTrack?.contains($0.edge) ?? true }
            guard let stop = place.stop, stop > 0, stop < line.stops.count - 1, let way = heading(from: stop) else {
                return open.flatMap { [($0, true), ($0, false)] }
            }
            guard let here = world.station(id: line.stops[stop]), let next = world.station(id: line.stops[stop + way]) else { return [] }
            let toward = WorldVector(next.location) - WorldVector(here.location)
            func facing(_ platform: TrackPlatform) -> (TrackPlatform, Bool)? {
                guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
                let direction = geometry.location(at: (platform.start + platform.end) / 2).direction
                let along = Double(direction.dx) * toward.x + Double(direction.dy) * toward.y
                return along == 0 ? nil : (platform, along > 0)
            }
            guard let named = line.routePreferences.first(where: { $0.from == stop - way && $0.to == stop && $0.lane == nil }) else {
                return open.compactMap(facing)
            }
            let listed = [named.platform] + named.alternates
            return open.filter { platform in listed.contains { $0.edge == platform.edge } }.compactMap(facing)
        }
        var trial = world
        var berths: [Berth] = []
        var taken = Set(world.trains.map(\.name))
        for place in places where short > 0 {
            let name = RealLineDepotAddition.newTrainNames(line: line.name, count: 1, taken: taken, in: language)[0]
            var placed: (world: GameWorld, berth: Berth)?
            for (platform, forward) in standings(at: place, in: trial) {
                guard case .edge(let number) = platform.edge else { continue }
                let edgeLength = trial.network.edge(platform.edge)?.length ?? 0
                let offset = forward ? platform.start + length : edgeLength - platform.start
                var attempt = trial
                do throws(GameError) {
                    let train: TrainID
                    if let type = own.type {
                        train = try attempt.purchaseTrain(named: name, as: type).id
                    } else {
                        train = try attempt.purchaseTrain(named: name).id
                    }
                    try attempt.setTrainCars(train, to: own.cars)
                    try attempt.setTrainPerformance(train, to: own.performance)
                    try attempt.placeTrain(train, at: .onEdge(TrackTraversal(edge: platform.edge, direction: forward ? .forward : .backward), offset: offset))
                    try attempt.setTrainContinuation(train, along: [], stoppingAt: offset)
                    try attempt.setTrainMovementRate(train, to: 512)
                } catch {
                    continue
                }
                placed = (attempt, Berth(name: name, edge: number, offset: offset, forward: forward))
                if placed != nil { break }
            }
            guard let placed else { continue }
            trial = placed.world
            berths.append(placed.berth)
            taken.insert(name)
            short -= 1
        }
        let trains = berths.isEmpty ? nil : NewTrains(type: own.type, cars: own.cars, performance: own.performance, berths: berths)
        return (trains, short)
    }
}
