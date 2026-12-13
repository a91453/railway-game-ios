import GameCore

// Decision 1374. Offline checks of a proposed four-track timetable and
// its stock. The caller supplies the actual routes and available trains.
// No placement, reservation or other game state is changed here.

struct QuadFormation: Hashable, Sendable {
    let type: TrainType?
    let cars: Int

    var isValid: Bool { (Train.minimumCars...Train.maximumCars).contains(cars) }
}

/// One face's usable length in world units and its independent operating
/// limit. A closed or unconfirmed face has no positive limit.
struct QuadPlatformLengthSpec: Hashable, Sendable {
    let usableLength: Int64
    let maxCars: Int
    var stoppingTolerance: Int64 = 2 * WorldCoordinate.unitsPerMetre

    struct Lengths: Equatable, Sendable {
        let centreSpan: Int64
        let operatingLength: Int64
        let nominalBody: Int64

        /// Preserve the built length and the 20 m design envelope even
        /// when the simulation places cars at the standard 16 m pitch.
        func designLength(existing: Int64 = 0) -> Int64 {
            max(existing, operatingLength, nominalBody)
        }
    }

    /// Total allowance at the two ends is one full car, at least 20 m.
    /// Adding the two halves together avoids rounding down odd pitches.
    func lengths(for formation: QuadFormation, realCarLengths: Bool) -> Lengths? {
        guard formation.isValid, stoppingTolerance >= 0 else { return nil }
        let cars = Int64(formation.cars)
        let pitch = Train.carPitch(of: formation.type, real: realCarLengths)
        let span = (cars - 1) * pitch
        let standard = RealBranchLine.platformLength(cars: formation.cars, of: formation.type, real: realCarLengths)
        let body = span + max(pitch, Train.realStandardCarLength)
        let (withMargin, overflow) = body.addingReportingOverflow(stoppingTolerance)
        guard !overflow else { return nil }
        return Lengths(
            centreSpan: span, operatingLength: realCarLengths ? max(standard, withMargin) : standard,
            nominalBody: cars * Train.realStandardCarLength
        )
    }

    func accepts(_ formation: QuadFormation, realCarLengths: Bool) -> Bool {
        guard formation.cars <= maxCars, let lengths = lengths(for: formation, realCarLengths: realCarLengths) else { return false }
        return usableLength >= lengths.designLength()
    }
}

/// A lead surveyed at its actual cross-section. Offsets are in world
/// units, positive to the right looking toward the last station.
struct QuadDepotLeadCheck: Sendable {
    enum Side: Sendable { case left, right }
    enum Rejection: Equatable, Sendable {
        case invalidSection, footInsideClearance, missingCrossingCorridor, unreachableTrack
    }

    let section: QuadCrossSection
    let side: Side
    let footOffset: Double
    let target: QuadTrackLaying.Track
    let verifiedCrossingCorridorID: String?

    /// Measure from the outermost centre, including any extra tracks.
    static func proposedFoot(in section: QuadCrossSection, side: Side) -> Double? {
        let offsets = section.tracks.map(\.offset)
        switch side {
        case .left: return offsets.min().map { $0 - RealLineDepotLayout.armReach }
        case .right: return offsets.max().map { $0 + RealLineDepotLayout.armReach }
        }
    }

    func rejection(for track: QuadTrackLaying.Track) -> Rejection? {
        guard track == target else { return .unreachableTrack }
        let tracks = section.tracks
        guard tracks.allSatisfy({ $0.offset.isFinite }),
              Set(tracks.map { QuadTrackLaying.Track(lane: $0.lane, up: $0.up) }).count == 4
        else { return .invalidSection }
        let ordered = tracks.sorted { side == .left ? $0.offset < $1.offset : $0.offset > $1.offset }
        let spacing = Double(RailwayNetwork.trackSpacing)
        guard let outer = ordered.first,
              zip(ordered, ordered.dropFirst()).allSatisfy({ abs($0.offset - $1.offset) >= spacing })
        else { return .invalidSection }
        let clearance = side == .left ? outer.offset - footOffset : footOffset - outer.offset
        guard footOffset.isFinite, clearance >= spacing else { return .footInsideClearance }
        // An ambiguous branch needs a more specific route before use.
        let matches = ordered.indices.filter { ordered[$0].lane == track.lane && ordered[$0].up == track.up }
        guard matches.count == 1, let index = matches.first else { return .unreachableTrack }
        if ordered[..<index].contains(where: { $0.lane == .express }),
           verifiedCrossingCorridorID?.contains(where: { !$0.isWhitespace }) != true {
            return .missingCrossingCorridor
        }
        return nil
    }
}

/// One physical parking space, shared by all formations.
struct QuadDepotBerth: Hashable, Sendable {
    let depotID: String
    let trackID: String
}

struct QuadFleetDispatcher: Sendable {
    /// A verified first leg, from the departure face to the next actual
    /// call. The track names the lane and direction out of the station.
    struct Leg: Hashable, Sendable {
        let from: Int
        let next: Int
        let track: QuadTrackLaying.Track
    }

    enum Source: Sendable {
        case platform
        case turnback(arrived: LineRun)
        case depot(QuadDepotBerth)
    }

    struct Candidate: Sendable {
        let id: TrainID
        let formation: QuadFormation
        let source: Source
        let leg: Leg
        let readyAt: Int64
    }

    struct Exit: Sendable {
        let lead: QuadDepotLeadCheck
        let usableLength: Int64
    }

    enum Selection: Equatable, Sendable {
        case selected(TrainID)
        case shortage
        case noReachableLead
    }

    let realCarLengths: Bool
    let exits: [QuadDepotBerth: Exit]

    /// Faces are keyed by the run's stop indices. An absent face at a
    /// call, a missing lane or an unlisted formation never implies local
    /// service or unrestricted access.
    func select(
        for run: LineRun, at second: Int64, faces: [Int: QuadPlatformLengthSpec],
        allowed: Set<QuadFormation>, among candidates: [Candidate]
    ) -> Selection {
        guard run.way == nil, let lane = run.lane else { return .shortage }
        let calls = run.calls
        guard calls.first == run.from, calls.last == run.to, let next = calls.dropFirst().first else { return .shortage }
        let leg = Leg(from: run.from, next: next, track: .init(lane: lane, up: run.isOutbound))
        let eligible = allowed.filter { formation in
            calls.allSatisfy { faces[$0]?.accepts(formation, realCarLengths: realCarLengths) == true }
        }
        var best: TrainID?
        var blocked = false
        for train in candidates where train.readyAt <= second && train.leg == leg && eligible.contains(train.formation) {
            switch train.source {
            case .platform:
                break
            case .turnback(let arrived):
                guard arrived.way == nil, arrived.to == run.from, arrived.isOutbound != run.isOutbound else { continue }
            case .depot(let berth):
                guard let exit = exits[berth], exit.lead.rejection(for: leg.track) == nil,
                      QuadPlatformLengthSpec(usableLength: exit.usableLength, maxCars: Train.maximumCars)
                        .accepts(train.formation, realCarLengths: realCarLengths)
                else {
                    blocked = true
                    continue
                }
            }
            if best.map({ train.id < $0 }) ?? true { best = train.id }
        }
        if let best { return .selected(best) }
        return blocked ? .noReachableLead : .shortage
    }
}

/// A continuous two-day audit. Times are absolute game seconds from
/// midnight. A movement owns a train until it is ready at the destination.
struct QuadDepotInventoryLedger: Sendable {
    struct Stock: Hashable, Sendable {
        let berth: QuadDepotBerth
        let formation: QuadFormation
    }

    struct Move: Sendable {
        enum Kind: Sendable { case service, transfer }
        let train: TrainID
        let from: Stock
        let to: QuadDepotBerth
        let departure: Int64
        let ready: Int64
        let kind: Kind
    }

    struct Balance: Equatable, Sendable {
        var opening = 0
        var arrivals = 0
        var transfersIn = 0
        var departures = 0
        var transfersOut = 0
        var closing = 0

        var isBalanced: Bool {
            opening + arrivals + transfersIn - departures - transfersOut == closing
        }
    }

    struct Day: Sendable {
        let balances: [Stock: Balance]
        let awayAtMidnight: Set<TrainID>
    }

    enum Issue: Hashable, Sendable {
        case invalidOpening(TrainID)
        case invalidMove(TrainID, second: Int64)
        case shortage(TrainID, Stock, second: Int64)
        case noSpace(QuadDepotBerth, second: Int64)
        case imbalance(Stock, day: Int)
        case drift(Stock, by: Int)
        case notReturned(TrainID)
    }

    struct Report: Sendable {
        let days: [Day]
        let issues: Set<Issue>
    }

    let berths: Set<QuadDepotBerth>
    let opening: [TrainID: Stock]

    private struct Event: Sendable {
        let second: Int64
        let index: Int
        let arriving: Bool
    }

    func audit(_ moves: [Move]) -> Report {
        let day = GameTime.secondsPerDay
        var issues: Set<Issue> = []
        var events: [Event] = []
        for (index, move) in moves.enumerated() {
            guard (0..<(2 * day)).contains(move.departure), move.ready > move.departure, move.from.formation.isValid else {
                issues.insert(.invalidMove(move.train, second: move.departure))
                continue
            }
            events.append(Event(second: move.departure, index: index, arriving: false))
            events.append(Event(second: move.ready, index: index, arriving: true))
        }
        // A set ready at this second can work a departure now. Preserve
        // input order for ties within each group.
        events.sort {
            if $0.second != $1.second { return $0.second < $1.second }
            if $0.arriving != $1.arriving { return $0.arriving }
            return $0.index < $1.index
        }

        var parked = opening
        var active: Set<Int> = []
        var occupancy: [QuadDepotBerth: Int] = [:]
        for (train, stock) in opening {
            if !stock.formation.isValid { issues.insert(.invalidOpening(train)) }
            occupancy[stock.berth, default: 0] += 1
        }
        func checkSpace(_ berth: QuadDepotBerth, at second: Int64) {
            if !berths.contains(berth) || occupancy[berth, default: 0] > 1 {
                issues.insert(.noSpace(berth, second: second))
            }
        }
        for berth in occupancy.keys { checkSpace(berth, at: 0) }

        var days: [Day] = []
        var cursor = 0
        for number in 1...2 {
            var rows: [Stock: Balance] = [:]
            for stock in parked.values { rows[stock, default: Balance()].opening += 1 }
            while cursor < events.count && events[cursor].second < Int64(number) * day {
                let second = events[cursor].second
                var entered: Set<QuadDepotBerth> = []
                repeat {
                    let event = events[cursor]
                    cursor += 1
                    let move = moves[event.index]
                    if event.arriving {
                        // A refused departure cannot credit a later arrival,
                        // even if the same train is now on another run.
                        guard active.remove(event.index) != nil else { continue }
                        let stock = Stock(berth: move.to, formation: move.from.formation)
                        parked[move.train] = stock
                        occupancy[move.to, default: 0] += 1
                        entered.insert(move.to)
                        switch move.kind {
                        case .service: rows[stock, default: Balance()].arrivals += 1
                        case .transfer: rows[stock, default: Balance()].transfersIn += 1
                        }
                    } else {
                        let stock = move.from
                        guard parked[move.train] == stock else {
                            issues.insert(.shortage(move.train, stock, second: second))
                            continue
                        }
                        parked.removeValue(forKey: move.train)
                        active.insert(event.index)
                        occupancy[stock.berth, default: 0] -= 1
                        switch move.kind {
                        case .service: rows[stock, default: Balance()].departures += 1
                        case .transfer: rows[stock, default: Balance()].transfersOut += 1
                        }
                    }
                } while cursor < events.count && events[cursor].second == second
                // A departure may release the space at this same second.
                for berth in entered { checkSpace(berth, at: second) }
            }
            for stock in parked.values { rows[stock, default: Balance()].closing += 1 }
            for (stock, row) in rows where !row.isBalanced { issues.insert(.imbalance(stock, day: number)) }
            let away = Set(active.map { moves[$0].train })
            days.append(Day(balances: rows, awayAtMidnight: away))
        }

        // Compare the actual 48-hour snapshot with the initial stock,
        // including rows emptied on day one and never touched again.
        var delta: [Stock: Int] = [:]
        for stock in opening.values { delta[stock, default: 0] -= 1 }
        for stock in parked.values { delta[stock, default: 0] += 1 }
        for (stock, difference) in delta where difference != 0 { issues.insert(.drift(stock, by: difference)) }
        for index in active { issues.insert(.notReturned(moves[index].train)) }
        return Report(days: days, issues: issues)
    }

    /// The same scheduled occurrence keeps its ID when a depot takes
    /// responsibility for it. Equal train names or stop counts do not
    /// identify a positioning run.
    struct Positioning: Hashable, Sendable {
        let layoutVersion: String
        let stopIDs: [String]
        let runID: String
        let day: Int
    }

    enum PositioningIssue: Hashable, Sendable {
        case missing(Positioning), duplicate(Positioning), unexpected(Positioning)
    }

    static func positioningIssues(
        before: [Positioning], retained: [Positioning], takenOverByDepot: [String: [Positioning]]
    ) -> Set<PositioningIssue> {
        var issues: Set<PositioningIssue> = []
        var expected: Set<Positioning> = []
        for run in before where !expected.insert(run).inserted { issues.insert(.duplicate(run)) }
        var seen: Set<Positioning> = []
        for run in retained + takenOverByDepot.values.flatMap({ $0 }) {
            if !expected.contains(run) { issues.insert(.unexpected(run)) }
            if !seen.insert(run).inserted { issues.insert(.duplicate(run)) }
        }
        for run in expected.subtracting(seen) { issues.insert(.missing(run)) }
        return issues
    }
}
