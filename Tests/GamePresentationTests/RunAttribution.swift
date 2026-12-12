import Foundation
@testable import GameCore

/// HEALTH-168 (decision 1322): a read-only observer of a world played a
/// minute a tick, for `DepotReturnReportTests` (`DEPOT_RETURN_ATTRIBUTION=1`):
/// which train each run of every timetabled line was sent out on, the
/// counted day's trips line by line with how late each ended and where it
/// lost the time, the empty runs with what the dispatcher saw as it sent
/// each, what each held train waited for, and each leg whose way to its
/// line's platform is not the way keeping left. It is handed the world
/// before and after each tick and changes neither: the report's checksum
/// is the same with it and without.
struct RunAttribution {
    struct TripKey: Hashable {
        let train: TrainID
        let sentOut: Int64
    }

    struct Seen {
        var trip: TrainTrip
        /// The train's timetable as the trip opened.
        let timetable: [ScheduledStop]
        /// The run it was sent out on (its index on its line), when paired.
        var run: Int?
    }

    struct Sent {
        let line: LineID
        let run: Int
        let day: Int64
        let at: Int64
        let train: TrainID?
    }

    struct Episode {
        let from: Int64
        var until: Int64
        let text: String
    }

    let counted: Int64
    let timetabled: [LineID]
    private(set) var trips: [TripKey: Seen] = [:]
    private(set) var sent: [Sent] = []
    /// Runs marked sent that no trip opened in the same tick answers.
    private(set) var unpaired: [Sent] = []
    private var runDays: [LineID: [Int64?]] = [:]
    private(set) var holds: [TrainID: [Episode]] = [:]
    /// Each empty run as it began, with what the world before it showed.
    private(set) var emptyRuns: [(at: Int64, text: String)] = []
    /// Each leg of a line whose shortest way to its platform is not the
    /// way keeping left, once for each track it is left from: the two
    /// ways, and which of them the line's trains take.
    private(set) var ways: [String: String] = [:]

    init(counted: Int64, world: GameWorld) {
        self.counted = counted
        timetabled = world.lines.filter(\.hasRuns).map(\.id)
        for id in timetabled { runDays[id] = world.line(id: id)?.runDays }
    }

    static func clock(_ seconds: Int64) -> String {
        let day = GameTime.floorDivide(seconds, GameTime.secondsPerDay)
        let rest = seconds - day * GameTime.secondsPerDay
        return String(format: "d%d %02d:%02d:%02d", day, rest / 3_600, rest % 3_600 / 60, rest % 60)
    }

    static func name(_ id: StationID, in world: GameWorld) -> String { world.station(id: id)?.name ?? "?" }

    static func edge(of train: Train) -> String {
        guard case .onEdge(let traversal, let offset)? = train.position else { return "-" }
        return "\(traversal.edge)\(traversal.direction == .forward ? "+" : "-")@\(offset / WorldCoordinate.unitsPerMetre)m"
    }

    /// What `train` does, in a few words.
    static func state(of train: Train, in world: GameWorld) -> String {
        let at = world.stationsStoppedAt(by: train.id).map { name($0, in: world) }.joined(separator: "/")
        let place = at.isEmpty ? "line \(edge(of: train))" : "at \(at) \(edge(of: train))"
        switch train.execution {
        case nil:
            return "\(place) idle"
        case .waitingAtStop(let stop, _)?:
            let last = train.timetable.last.map { name($0.station, in: world) } ?? "?"
            return "\(place) \(train.isDeadheading ? "empty" : "service") waiting stop \(stop)/\(train.timetable.count - 1) to \(last)"
        case .travellingToStop(let stop, _)?:
            let next = name(train.timetable[stop].station, in: world)
            let last = train.timetable.last.map { name($0.station, in: world) } ?? "?"
            return "\(place) \(train.isDeadheading ? "empty" : "service") to \(next) (ends \(last) \(clock(train.timetable[train.timetable.count - 1].arrival.seconds).suffix(8)))"
        }
    }

    /// The world moved from `before` to `world` in one tick.
    mutating func observe(_ world: GameWorld, before: GameWorld) {
        let since = before.clock.now.seconds
        let now = world.clock.now.seconds
        // The trips, each with its train's timetable as it opened.
        var opened: [TripKey] = []
        for trip in world.tripLog {
            let key = TripKey(train: trip.train, sentOut: trip.sentOut.seconds)
            if trips[key] != nil {
                trips[key]!.trip = trip
            } else {
                trips[key] = Seen(trip: trip, timetable: trip.isRunning ? world.train(id: trip.train)?.timetable ?? [] : [], run: nil)
                opened.append(key)
            }
        }
        // The runs sent out in the tick, each paired with the trip opened
        // for it: of its line, a service, from its first stop, the earlier
        // run the trip due to leave first.
        for id in timetabled {
            guard let line = world.line(id: id), let old = runDays[id] else { continue }
            runDays[id] = line.runDays
            let new = line.runs.indices.filter { $0 < old.count ? line.runDays[$0] != old[$0] : line.runDays[$0] != nil }
                .sorted { (line.runs[$0].start(onDay: line.runDays[$0] ?? 0), $0) < (line.runs[$1].start(onDay: line.runDays[$1] ?? 0), $1) }
            var free = opened.filter { trips[$0]?.trip.line == id && trips[$0]?.trip.isDeadhead == false && trips[$0]?.run == nil }
                .sorted { (trips[$0]!.trip.scheduledDeparture, $0.train) < (trips[$1]!.trip.scheduledDeparture, $1.train) }
            for index in new {
                guard let day = line.runDays[index] else { continue }
                let run = line.runs[index]
                let first = line.stops[run.from], last = line.stops[run.to]
                if let slot = free.firstIndex(where: { trips[$0]!.trip.from == first && trips[$0]!.trip.to == last }) {
                    let key = free.remove(at: slot)
                    trips[key]!.run = index
                    sent.append(Sent(line: id, run: index, day: day, at: key.sentOut, train: key.train))
                } else {
                    unpaired.append(Sent(line: id, run: index, day: day, at: since, train: nil))
                }
            }
        }
        // The empty runs begun in the tick, and what the world before
        // showed of each train.
        for key in opened {
            guard let seen = trips[key], seen.trip.isDeadhead, let train = before.train(id: key.train),
                  let lineID = seen.trip.line, let line = before.line(id: lineID) else { continue }
            var text = "\(train.name) \(Self.name(seen.trip.from, in: world)) -> \(Self.name(seen.trip.to, in: world)) (\(line.name))"
            if before.station(id: seen.trip.from)?.isDepot == true {
                text += " out of depot"
            } else {
                text += " " + Self.entryFacts(of: train, on: line, at: seen.trip.from, in: before)
            }
            emptyRuns.append((key.sentOut, text))
        }
        // The legs whose way to the line's platform is not the way keeping
        // left, as a train waits to leave on each.
        for train in world.trains {
            guard case .waitingAtStop(let stop, let cycle)? = train.execution, !train.isDeadheading,
                  let next = train.call(after: stop, cycle: cycle), let placement = train.placement,
                  let line = world.assignedLine(of: train.id).flatMap({ world.line(id: $0) }) else { continue }
            var lines = GameWorld.TrainLineIndex()
            guard let preference = world.routePreference(for: train, from: stop, to: next.stop, known: &lines), preference.tracks.isEmpty else { continue }
            let start = train.timetable[stop].reverses ? world.turnedRound(placement).position : placement.position
            guard case .onEdge(let from, _) = start else { continue }
            let key = "\(line.name) \(Self.name(train.timetable[stop].station, in: world))>\(Self.name(train.timetable[next.stop].station, in: world)) from \(from.edge)"
            guard ways[key] == nil else { continue }
            var paths = GameWorld.PathMemo()
            let platform = preference.platform
            guard let last = world.network.edge(platform.edge) else { continue }
            let fitting = Set(world.berths(of: platform.station, length: train.length).filter { berth in
                berth.traversal.edge == platform.edge && (berth.traversal.direction == .forward ? berth.offset == platform.end : berth.offset == last.length - platform.start)
            })
            guard let shortest = world.path(from: start, toStation: preference.platform.station, length: train.length, eligible: fitting, memo: &paths),
                  let kept = world.path(from: start, toStation: preference.platform.station, length: train.length, eligible: fitting, keepingLeft: true, memo: &paths),
                  let taken = world.preferredPath(from: start, preference: preference, length: train.length, memo: &paths) else { continue }
            guard kept.traversals != shortest.traversals else {
                ways[key] = ""
                continue
            }
            func told(_ path: TrainPath) -> String {
                let apart = path.traversals.indices.first { !kept.traversals.indices.contains($0) || !shortest.traversals.indices.contains($0) || kept.traversals[$0] != shortest.traversals[$0] } ?? 0
                let edges = path.traversals.dropFirst(apart).prefix(3).map { "\($0.edge)" }.joined(separator: ",")
                return "\(path.distance / WorldCoordinate.unitsPerMetre) m, \(world.crossovers(on: path)) crossovers, parts at \(edges)"
            }
            ways[key] = "to platform \(preference.platform.edge): shortest \(told(shortest)); keeping left \(told(kept)); takes \(taken.traversals == kept.traversals ? "the way keeping left" : taken.traversals == shortest.traversals ? "the shortest" : "another")"
        }
        // What each train in service is held by, a minute at a time.
        let waits = world.isTrafficControlEnabled ? Dictionary(world.routeWaits().map { ($0.train, $0) }, uniquingKeysWith: { a, _ in a }) : [:]
        for train in world.trains where train.execution != nil {
            var text: String?
            if let wait = waits[train.id] {
                text = "waits for \(world.train(id: wait.holder).map { Self.brief($0, in: world) } ?? "?")\(wait.isDeadlocked ? " DEADLOCK" : "") \(Self.leg(of: train, in: world))"
            } else if !world.isTrafficControlEnabled {
                switch train.execution {
                case .travellingToStop?:
                    let stands = before.train(id: train.id).map { $0.position == train.position && $0.execution == train.execution } ?? false
                    if let held = world.heldUp(train, within: 60_000 * WorldCoordinate.unitsPerMetre), stands || (world.spacingAllowances[train.id]?.left ?? .max) < .max {
                        text = "\(stands ? "stands" : "slowed") \(held.why) by \(world.train(id: held.by).map { Self.brief($0, in: world) } ?? "?") \(Self.leg(of: train, in: world))"
                    } else if stands {
                        text = "stands on \(Self.edgeID(of: train)) \(Self.leg(of: train, in: world)) allowance \(world.spacingAllowances[train.id].map { $0.left == .max ? "max" : "\($0.left / WorldCoordinate.unitsPerMetre) m" } ?? "none")"
                    }
                case .waitingAtStop(let stop, let cycle)?:
                    if let due = world.departureDue(of: train), due.seconds < now, train.call(after: stop, cycle: cycle) != nil {
                        var paths = GameWorld.PathMemo()
                        var candidate = world.leaving(train, stop: stop, cycle: cycle).train
                        var listed = ""
                        if case .setsOff(let preferred, _)? = world.preferredLeaving(train, stop: stop, cycle: cycle, memo: &paths) {
                            candidate = preferred
                            listed = " (its line's way)"
                        }
                        let here = Self.name(train.timetable[stop].station, in: world)
                        if let moved = candidate, let held = world.heldUp(moved, within: 60_000 * WorldCoordinate.unitsPerMetre) {
                            text = "kept at \(here) \(held.why) by \(world.train(id: held.by).map { Self.brief($0, in: world) } ?? "?"), its way\(listed) ends on \(moved.movement.edges.last.map { "\($0)" } ?? "-")"
                        } else if let moved = candidate, world.waitsForPlatform(moved), case .travellingToStop(let to, let c)? = moved.execution {
                            let station = moved.timetable[to].station
                            let waits = world.platformWaits(station, for: moved, over: world.platformTimes(of: moved, stop: to, cycle: c)) ?? [:]
                            var taken: [String] = []
                            for (edge, until) in waits.sorted(by: { $0.key < $1.key }) where until > 1 {
                                let on = world.trains.filter { $0.id != train.id && world.bodyStretches(of: $0).contains { $0.traversal.edge == edge } }
                                let bound = world.trains.filter { other in
                                    guard other.id != train.id, case .travellingToStop(let s, _)? = other.execution, other.timetable[s].station == station else { return false }
                                    return other.movement.edges.last == edge
                                }
                                taken.append("\(edge) until \(until == .max ? "ever" : String(Self.clock(until).suffix(8))) by [\((on + bound).map { Self.brief($0, in: world) }.joined(separator: "; "))]")
                            }
                            text = "kept at \(here) for platform \(moved.movement.edges.last.map { "\($0)" } ?? "-")\(listed) at \(Self.name(station, in: world)); taken: \(taken.joined(separator: ", "))"
                        } else {
                            text = "kept at \(here) past its time"
                        }
                    }
                case nil:
                    break
                }
            }
            guard let text else { continue }
            if var last = holds[train.id]?.last, last.until == since, last.text == text {
                last.until = now
                holds[train.id]![holds[train.id]!.count - 1] = last
            } else {
                holds[train.id, default: []].append(Episode(from: now, until: now, text: text))
            }
        }
    }

    /// `train` in a few words that stay the same while it runs a leg.
    static func brief(_ train: Train, in world: GameWorld) -> String {
        guard train.execution != nil, let first = train.timetable.first, let last = train.timetable.last else {
            let at = world.stationsStoppedAt(by: train.id).map { name($0, in: world) }.joined(separator: "/")
            return "\(train.name) idle at \(at.isEmpty ? "line" : at) on \(edgeID(of: train))"
        }
        return "\(train.name) \(train.isDeadheading ? "empty" : "service") \(name(first.station, in: world)) \(clock(first.departure.seconds).suffix(8).prefix(5))>\(name(last.station, in: world)) \(leg(of: train, in: world))"
    }

    static func edgeID(of train: Train) -> String {
        guard case .onEdge(let traversal, _)? = train.position else { return "-" }
        return "\(traversal.edge)"
    }

    /// The leg `train` is on or waits to leave on.
    static func leg(of train: Train, in world: GameWorld) -> String {
        switch train.execution {
        case .waitingAtStop(let stop, _)?: "at \(name(train.timetable[stop].station, in: world)) on \(edgeID(of: train))"
        case .travellingToStop(let stop, _)?: "to \(name(train.timetable[stop].station, in: world)) ending on \(train.movement.edges.last.map { "\($0)" } ?? edgeID(of: train))"
        case nil: "idle"
        }
    }

    /// What `world` showed of `train`, idle at `station`, as its line sent
    /// it on an empty run from there.
    static func entryFacts(of train: Train, on line: ServiceLine, at station: StationID, in world: GameWorld) -> String {
        let now = world.clock.now.seconds
        let waiting = line.trains.compactMap { world.train(id: $0) }.filter { $0.execution == nil && world.isStopped($0, at: station) }
        let starts = world.pendingRunStarts(of: line, from: station).sorted()
        let within = starts.filter { $0 <= now + GameWorld.runDepotLookahead }
        var text = "waiting there \(waiting.map(\.name).joined(separator: ",")); runs from there within 2 h: \(within.count), next \(starts.first.map { String(clock($0).suffix(8)) } ?? "none")"
        guard world.isTrafficControlEnabled else {
            // Decision 228: makes way for a train bound for its platform.
            let edges = Set(world.bodyStretches(of: train).map(\.traversal.edge))
            let bound = world.trains.filter { other in
                guard case .travellingToStop? = other.execution else { return false }
                return other.movement.edges.last.map(edges.contains) == true
            }
            text += "; bound for its platform [\(bound.map { "\($0.name): \(state(of: $0, in: world))" }.joined(separator: "; "))]"
            text += "; would leave at \(world.runLeaving(of: train, at: station, readyAt: now).map { String(clock($0).suffix(8)) } ?? "never")"
            return text
        }
        var memo = GameWorld.DispatchMemo()
        let inTheWay = world.trainsInTheWay(memo: &memo.directions).contains(train.id)
        let due = starts.contains { $0 - LineRun.earliestDispatch <= now }
        text += "; a run due now \(due); in the way \(inTheWay)"
        if let next = starts.first {
            text += "; leavesBeforeBack \(world.leavesBeforeBack(train, of: line, on: next)); trackWanted \(world.trackWanted(of: train, before: next, memo: &memo.directions))"
        }
        let edges = Set(world.bodyStretches(of: train).map(\.traversal.edge))
        let bound = world.trains.filter { other in
            guard other.id != train.id, case .travellingToStop? = other.execution else { return false }
            return other.movement.edges.last.map(edges.contains) == true
        }
        text += "; bound for its track [\(bound.map { "\($0.name): \(state(of: $0, in: world))" }.joined(separator: "; "))]"
        let waiters = world.routeWaits().filter { $0.holder == train.id }.compactMap { wait in world.train(id: wait.train).map { "\($0.name): \(state(of: $0, in: world))" } }
        text += "; waiting for it [\(waiters.joined(separator: "; "))]"
        let held = world.heldRunDepartures(memo: &memo.directions).filter { $0.train != train.id }.compactMap { world.train(id: $0.train)?.name }
        text += "; due runs held [\(held.joined(separator: ","))]"
        return text
    }

    // MARK: - The counted day

    /// Whether `trip` ended on the counted day as the line accounts count
    /// it: at its last call, not interrupted, a service; in the hours
    /// settled into that day, which end after its first second and at the
    /// next day's first.
    func counts(_ trip: TrainTrip) -> Bool {
        guard !trip.isDeadhead, !trip.isInterrupted, let arrival = trip.arrival?.seconds else { return false }
        return arrival > counted * GameTime.secondsPerDay && arrival <= (counted + 1) * GameTime.secondsPerDay
    }

    /// Where `seen`'s trip lost its time: each call's arrival and departure
    /// against the timetable it opened with.
    func profile(of seen: Seen, in world: GameWorld) -> String {
        var parts: [String] = []
        for (index, call) in seen.trip.calls.enumerated() {
            // The calls made are the timetable's stops in order (a pass is
            // not a call): matched by station from where the last one was.
            guard let stop = seen.timetable.first(where: { $0.station == call.station }) else { continue }
            let arrive = index == 0 ? nil : Optional(call.arrival.seconds - stop.arrival.seconds)
            let leave = call.departure.map { $0.seconds - stop.departure.seconds }
            parts.append("\(Self.name(call.station, in: world)) \(arrive.map { "a\($0 >= 0 ? "+" : "")\($0)" } ?? "sent\(call.arrival.seconds - stop.departure.seconds)") \(leave.map { "d\($0 >= 0 ? "+" : "")\($0)" } ?? "")")
        }
        return parts.joined(separator: " | ")
    }

    /// The counted day's ledger of every timetabled line, the late trips
    /// one by one, and whether the trips add up to the lines' accounts.
    func ledger(of world: GameWorld, notSent: (ServiceLine) -> [Int]) -> String {
        var text = ""
        var total = (runs: 0, missed: 0, trips: 0, late: 0)
        for id in timetabled {
            guard let line = world.line(id: id) else { continue }
            let real = world.acquisitions.first { $0.line == id }?.realLine ?? "-"
            let scheduled = line.runs.indices.filter { line.runs[$0].runs(onDay: counted) && line.sends(line.runs[$0]) }
            let missed = notSent(line)
            let mine = trips.values.filter { $0.trip.line == id && counts($0.trip) }
            let late = mine.filter { $0.trip.isLate == true }
            let tally = world.lineDays(id).first { $0.day == counted }?.tally
            let agrees = tally.map { $0.trips == Int64(mine.count) && $0.lateTrips == Int64(late.count) } ?? false
            text += "ATTRIBUTION line \(real) \(line.name): \(scheduled.count) runs, not sent \(missed); trips \(mine.count), late \(late.count); accounts \(tally.map { "\($0.trips)/\($0.lateTrips)" } ?? "none") \(agrees ? "AGREES" : "DIFFERS"); \(line.depots.count) depots, \(line.trains.count) trains\n"
            total.runs += scheduled.count
            total.missed += missed.count
            total.trips += mine.count
            total.late += late.count
            for index in missed {
                let run = line.runs[index]
                text += "ATTRIBUTION   not sent run \(index): \(Self.name(line.stops[run.from], in: world)) \(Self.clock(run.start(onDay: counted)).suffix(8)) -> \(Self.name(line.stops[run.to], in: world))\n"
            }
            for seen in late.sorted(by: { ($0.trip.arrival!, $0.trip.train) < ($1.trip.arrival!, $1.trip.train) }) {
                let trip = seen.trip
                text += "ATTRIBUTION   late run \(seen.run.map(String.init) ?? "?") \(world.train(id: trip.train)?.name ?? "?"): \(Self.name(trip.from, in: world)) \(Self.clock(trip.scheduledDeparture.seconds).suffix(8)) -> \(Self.name(trip.to, in: world)) due \(Self.clock(trip.scheduledArrival.seconds).suffix(8)) +\(trip.delay ?? 0) s; sent \(Self.clock(trip.sentOut.seconds).suffix(8)); \(profile(of: seen, in: world))\n"
            }
        }
        text += "ATTRIBUTION total: \(total.runs) runs, \(total.missed) not sent, \(total.trips) trips, \(total.late) late; unpaired \(unpaired.count)\n"
        for (key, way) in ways.sorted(by: { $0.key < $1.key }) where !way.isEmpty {
            text += "ATTRIBUTION way \(key) \(way)\n"
        }
        return text
    }

    /// Every trip of line `id`'s trains from `from` to `until`, train by
    /// train: the sets' day.
    func diagram(of id: LineID, from: Int64, until: Int64, in world: GameWorld) -> String {
        guard let line = world.line(id: id) else { return "" }
        var text = ""
        for train in line.trains {
            let mine = trips.filter { $0.key.train == train && $0.key.sentOut >= from && $0.key.sentOut <= until }.sorted { $0.key.sentOut < $1.key.sentOut }
            text += "ATTRIBUTION set \(world.train(id: train)?.name ?? "?"):\n"
            for (key, seen) in mine {
                let trip = seen.trip
                let left = trip.departure.map { String(Self.clock($0.seconds).suffix(8)) } ?? "-"
                let arrived = trip.arrival.map { String(Self.clock($0.seconds).suffix(8)) } ?? "running"
                text += "ATTRIBUTION     \(Self.clock(key.sentOut)) \(trip.isDeadhead ? "EMPTY" : "run \(seen.run.map(String.init) ?? "?")") \(Self.name(trip.from, in: world)) due \(Self.clock(trip.scheduledDeparture.seconds).suffix(8)) left \(left) -> \(Self.name(trip.to, in: world)) due \(Self.clock(trip.scheduledArrival.seconds).suffix(8)) arrived \(arrived)\(trip.isInterrupted ? " INTERRUPTED" : "")\(trip.delay.map { " (\($0 >= 0 ? "+" : "")\($0) s)" } ?? "")\n"
            }
        }
        return text
    }

    /// `DEPOT_RETURN_ATTRIBUTION=all`: the empty runs from three hours
    /// before the counted day to three after it, each with what the
    /// dispatcher saw; what kept each train whose trip ended late, within
    /// that trip; and every line's sets' day.
    func detail(of world: GameWorld) -> String {
        let dayStart = counted * GameTime.secondsPerDay
        var text = ""
        for run in emptyRuns where run.at >= dayStart - 3 * 3_600 && run.at < dayStart + 27 * 3_600 {
            text += "ATTRIBUTION empty \(Self.clock(run.at)): \(run.text)\n"
        }
        for seen in trips.values.filter({ counts($0.trip) && $0.trip.isLate == true }).sorted(by: { ($0.trip.arrival!, $0.trip.train) < ($1.trip.arrival!, $1.trip.train) }) {
            let trip = seen.trip
            let name = world.train(id: trip.train)?.name ?? "?"
            for episode in holds[trip.train] ?? [] where episode.until >= trip.sentOut.seconds && episode.from <= trip.arrival!.seconds {
                text += "ATTRIBUTION hold \(name) run \(seen.run.map(String.init) ?? "?") \(Self.clock(episode.from))..\(Self.clock(episode.until).suffix(8)): \(episode.text)\n"
            }
        }
        for id in timetabled {
            text += diagram(of: id, from: dayStart - 6 * 3_600, until: dayStart + 30 * 3_600, in: world)
        }
        return text
    }

    // MARK: - The runs watched

    /// `DEPOT_RETURN_ATTRIBUTION_RUNS=<real line>=<run>,<run>;<real line>=…`:
    /// the runs to watch on game day `day`, on the lines of `world` bought
    /// as those real lines. A run is named by its index on its line, as
    /// the ledger numbers it, or as `<first station>@<hh:mm>` (小倉@11:45),
    /// which finds it wherever a change of the timetable's order puts it.
    static func watched(_ spec: String?, day: Int64, in world: GameWorld) -> [(line: LineID, run: Int)] {
        (spec ?? "").split(separator: ";").flatMap { part -> [(line: LineID, run: Int)] in
            let sides = part.split(separator: "=")
            guard sides.count == 2, let line = world.acquisitions.first(where: { $0.realLine == String(sides[0]) })?.line.flatMap({ world.line(id: $0) }) else { return [] }
            return sides[1].split(separator: ",").flatMap { token -> [Int] in
                if let index = Int(token) { return line.runs.indices.contains(index) ? [index] : [] }
                let named = token.split(separator: "@"), clock = (named.last ?? "").split(separator: ":").compactMap { Int64($0) }
                guard named.count == 2, clock.count == 2 else { return [] }
                return line.runs.indices.filter { index in
                    let run = line.runs[index]
                    return run.runs(onDay: day) && world.station(id: line.stops[run.from])?.name == String(named[0])
                        && run.start(onDay: day) - day * GameTime.secondsPerDay == clock[0] * 3_600 + clock[1] * 60
                }
            }.map { (line.id, $0) }
        }
    }

    /// From this long before a watched run's first departure until its
    /// last chance has passed, the dispatcher's view of it is told.
    static let watchLead: Int64 = 45 * 60

    /// What the dispatcher is about to find for run `index` of `line` on
    /// `day`: the train ready to take it, the runs still to go from its
    /// first stop, the train it would bring out of a depot or send into
    /// one now, what each depot's first train would need to come out for
    /// it, and where each of the line's trains is. `nil` outside the run's
    /// window; "sent" once it has gone.
    static func readiness(of index: Int, on line: ServiceLine, day: Int64, in world: GameWorld) -> String? {
        let run = line.runs[index]
        let start = run.start(onDay: day), now = world.clock.now.seconds
        guard now >= start - watchLead, now <= start + LineRun.latestDispatch + 60 else { return nil }
        if (line.runDays[index] ?? -1) >= day { return "sent" }
        let first = line.stops[run.from]
        var parts: [String] = []
        var memo = GameWorld.DirectionMemo()
        for id in line.trains {
            guard let train = world.train(id: id) else { continue }
            guard world.isStopped(train, at: first) else {
                parts.append("\(train.name) \(state(of: train, in: world))\(world.lateness(of: id).map { " late \($0)" } ?? "")")
                continue
            }
            if train.execution != nil {
                parts.append("\(train.name) THERE busy: \(state(of: train, in: world))")
            } else if let trip = world.runTrip(of: line, run, for: train) {
                let timetable = trip.timetable(run, calling: line.stops, day: day, sentOutAt: world.clock.now)
                var route = "free"
                if world.isTrafficControlEnabled, let leaving = world.sentOut(train, on: timetable), case .held(let by) = world.reservingDeparture(leaving, memo: &memo) {
                    route = "held by \(world.train(id: by).map { brief($0, in: world) } ?? "?")"
                }
                parts.append("\(train.name) THERE idle on \(edgeID(of: train)), route \(route)")
            } else {
                parts.append("\(train.name) THERE idle on \(edgeID(of: train)), NO WAY")
            }
        }
        let ready = world.readyRunTrain(of: line, run, day: day).map { world.trains[$0.index].name } ?? "NONE"
        var dispatch = GameWorld.DispatchMemo()
        let out = world.runTrainLeavingDepot(of: line, memo: &dispatch).map { "\(world.trains[$0.index].name) -> \($0.trip.deadhead.map { name($0.to, in: world) + ", lead \(GameWorld.lead(of: $0)) min" } ?? "?")" } ?? "none"
        let into = world.runTrainEnteringDepot(of: line, memo: &dispatch).map { "\(world.trains[$0.index].name) -> \($0.trip.deadhead.map { name($0.to, in: world) } ?? "?")" } ?? "none"
        // What a train out of each depot would need.
        var pull = ""
        for depot in line.depots {
            guard let train = line.trains.compactMap({ world.train(id: $0) }).first(where: { $0.execution == nil && $0.movement.rate > 0 && world.isStopped($0, at: depot) }) else {
                pull += " [\(name(depot, in: world)): empty]"
                continue
            }
            guard let trip = world.emptyRun(of: line, for: train, to: [first]), let deadhead = trip.deadhead else {
                pull += " [\(name(depot, in: world)): \(train.name) no way]"
                continue
            }
            var held = "-"
            if world.isTrafficControlEnabled, let leaving = world.firstDeparture(of: train, on: trip, calling: line.stops) {
                if case .held(let by) = world.reservingDeparture(leaving, memo: &memo) { held = "held by \(world.train(id: by)?.name ?? "?")" } else { held = "free" }
            }
            pull += " [\(name(depot, in: world)): \(train.name) lead \(GameWorld.lead(of: deadhead)) min, route \(held)]"
        }
        let starts = world.pendingRunStarts(of: line, from: first).sorted().prefix(4).map { String(clock($0).suffix(8)) }
        return "ready \(ready); pending from there \(starts); out of a depot now \(out); into a depot now \(into); depots\(pull)\n      " + parts.joined(separator: "\n      ")
    }
}
