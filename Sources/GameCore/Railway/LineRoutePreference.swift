// Decision 61: dispatch.pathIds translated to a player's directed edge
// walk and destination platform. Plan data belongs to a line service,
// never to a station or a ScheduledStop. Distances use 64 units/metre.

/// A preferred physical path for one directed leg of a line service.
/// `from` and `to` are indices in the line's stops, including for patterns.
/// `tracks` includes the starting edge and the destination platform edge.
/// An empty walk selects only the platform, leaving the path automatic.
public struct LineRoutePreference: Hashable, Sendable, Codable {
    public let from: Int
    public let to: Int
    public let tracks: [TrackTraversal]
    public let platform: TrackPlatform
    /// PLATFORM-BOOK PB-2 (decision 740): the platforms of the same station
    /// to try after `platform`, in order, at most ``maximumAlternates``,
    /// each once and none of them `platform`. With any, the leg's trains
    /// stop only at `platform` or one of these (see
    /// ``platformList``); with none, as before, at any.
    public let alternates: [TrackPlatform]
    /// Decision 1304: the lane whose runs take this preference
    /// (``LineRun/lane``), so a leg both a stopping and a fast run drive
    /// can name a way for each; `nil`, as every preference was before, for
    /// the leg's runs of no lane, and for a lane's runs where the leg names
    /// nothing for their lane (see `preference(from:to:lane:)` of a
    /// sequence of preferences).
    public let lane: RunLane?

    /// Decision 740: how many platforms a leg's list may name after its
    /// first: four in all.
    public static let maximumAlternates = 3

    public init(from: Int, to: Int, tracks: [TrackTraversal] = [], platform: TrackPlatform, alternates: [TrackPlatform] = [], lane: RunLane? = nil) {
        self.from = from
        self.to = to
        self.tracks = tracks
        self.platform = platform
        self.alternates = alternates
        self.lane = lane
    }

    /// Decision 1304: what a service has one preference for: a directed
    /// leg and a lane (or none).
    struct Leg: Hashable {
        let from: Int
        let to: Int
        let lane: RunLane?
    }

    var leg: Leg { Leg(from: from, to: to, lane: lane) }

    /// Decision 1304: the same leg and lane, to `platform` alone, its way
    /// there automatic: one platform of the leg's list (decision 740).
    func toPlatformAlone(_ platform: TrackPlatform) -> LineRoutePreference {
        LineRoutePreference(from: from, to: to, platform: platform, lane: lane)
    }

    /// Decision 740: `platform` and then `alternates`, when there are
    /// alternates; `nil` for a preference of one platform.
    public var platformList: [TrackPlatform]? {
        alternates.isEmpty ? nil : [platform] + alternates
    }

    /// Decision 740: whether `alternates` are a list `platform`'s leg may
    /// have: at most ``maximumAlternates``, at `platform`'s station, each
    /// once, none of them `platform`.
    var hasValidAlternates: Bool {
        alternates.count <= Self.maximumAlternates
            && alternates.allSatisfy { $0.station == platform.station && $0 != platform && $0.start >= 0 && $0.end > $0.start && ($0.edge.networkNumber ?? 0) >= 1 }
            && Set(alternates).count == alternates.count
    }

    /// Decision 687: the same leg and walk, to `platform` (the one it
    /// named, lengthened).
    func onPlatform(_ platform: TrackPlatform) -> LineRoutePreference {
        LineRoutePreference(from: from, to: to, tracks: tracks, platform: platform, alternates: alternates, lane: lane)
    }

    /// Decision 740: the same, with `old` replaced by `new` wherever it
    /// names it, first or after (a platform lengthened, decision 687).
    func replacing(_ old: TrackPlatform, with new: TrackPlatform) -> LineRoutePreference {
        LineRoutePreference(from: from, to: to, tracks: tracks, platform: platform == old ? new : platform, alternates: alternates.map { $0 == old ? new : $0 }, lane: lane)
    }

    /// The same platforms, walk and lane for the leg from `from` to `to`.
    func between(_ from: Int, _ to: Int) -> LineRoutePreference {
        LineRoutePreference(from: from, to: to, tracks: tracks, platform: platform, alternates: alternates, lane: lane)
    }

    private enum CodingKeys: String, CodingKey { case from, to, tracks, platform, alternates, lane }
    private struct Track: Codable {
        let edge: Int
        let forward: Bool
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let tracks = try c.decode([Track].self, forKey: .tracks)
        guard tracks.allSatisfy({ $0.edge >= 1 }) else {
            throw DecodingError.dataCorruptedError(forKey: .tracks, in: c, debugDescription: "Track IDs start at 1.")
        }
        self.init(from: try c.decode(Int.self, forKey: .from), to: try c.decode(Int.self, forKey: .to),
                  tracks: tracks.map { TrackTraversal(edge: .edge($0.edge), direction: $0.forward ? .forward : .backward) },
                  platform: try c.decode(TrackPlatform.self, forKey: .platform),
                  alternates: c.contains(.alternates) ? try c.decode([TrackPlatform].self, forKey: .alternates) : [],
                  // Decision 1304 (save version 129): the key is there only
                  // for a lane's preference.
                  lane: try c.decodeIfPresent(RunLane.self, forKey: .lane))
        guard from >= 0, to >= 0, from != to, platform.start >= 0, platform.end > platform.start,
              self.tracks.isEmpty || self.tracks.last?.edge == platform.edge else {
            throw DecodingError.dataCorruptedError(forKey: .platform, in: c, debugDescription: "A preference needs distinct nonnegative calls and a platform on its last track.")
        }
        guard hasValidAlternates else {
            throw DecodingError.dataCorruptedError(forKey: .alternates, in: c, debugDescription: "A preference's other platforms are at most three of its platform's station, each once.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(from, forKey: .from)
        try c.encode(to, forKey: .to)
        try c.encode(tracks.map { Track(edge: $0.edge.networkNumber!, forward: $0.direction == .forward) }, forKey: .tracks)
        try c.encode(platform, forKey: .platform)
        if !alternates.isEmpty { try c.encode(alternates, forKey: .alternates) }
        try c.encodeIfPresent(lane, forKey: .lane)
    }
}

extension Sequence where Element == LineRoutePreference {
    /// Decision 1304: the preference for the leg from stop `from` to stop
    /// `to` that a train of `lane` takes: the one of its lane, or else the
    /// one of no lane; for a train of no lane only the one of no lane, so a
    /// lane's preference never takes a train that is not of it. `lane`
    /// is asked for only when the leg has a lane's preference: no leg had
    /// before, and working out a train's lane reads its line's runs.
    func preference(from: Int, to: Int, lanedBy lane: () -> RunLane?) -> LineRoutePreference? {
        var shared: LineRoutePreference?
        var laned = false
        for route in self where route.from == from && route.to == to {
            if route.lane != nil {
                laned = true
            } else if shared == nil {
                shared = route
            }
        }
        guard laned, let lane = lane() else { return shared }
        return first { $0.from == from && $0.to == to && $0.lane == lane } ?? shared
    }

    /// ``preference(from:to:lanedBy:)`` for a lane already known; with
    /// none, the leg's preference of no lane.
    func preference(from: Int, to: Int, lane: RunLane? = nil) -> LineRoutePreference? {
        guard let lane else { return first { $0.from == from && $0.to == to && $0.lane == nil } }
        return preference(from: from, to: to) { lane }
    }
}

extension ServiceLine {
    func routes(ofService service: Int) -> [LineRoutePreference] {
        service == 0 ? routePreferences : patterns[service - 1].routePreferences
    }

    /// The timetable's ordered stop indices, including the return calls.
    func routeOrder(service: Int, direction: RingDirection = .inner) -> [Int] {
        if isRing { return ringCalls(direction) }
        let calls = calls(ofService: service)
        return calls + calls.dropLast().reversed()
    }

    var validRoutePreferences: Bool {
        guard Self.isStopList(stops) else { return false }
        for service in 0..<serviceCount {
            if service > 0, !LinePattern.isCallList(patterns[service - 1].calls, stopCount: stops.count) { return false }
            let order = routeOrder(service: service)
            // Decision 1304: one preference for a leg and lane, so a leg
            // may have one of no lane and one of each lane. A pattern's
            // has no lane: only runs have lanes, and a line with patterns
            // has no runs. Whether the line has a run of the lane is not
            // asked: changing a line's stops takes its runs and leaves its
            // preferences, and the two are set one after the other.
            var keys: Set<LineRoutePreference.Leg> = []
            for route in routes(ofService: service) {
                guard isValidRoute(route, order: order), service == 0 || route.lane == nil, keys.insert(route.leg).inserted else { return false }
            }
        }
        return true
    }

    /// For each of `old`'s stops, its index in `new`, or `nil` where `new`
    /// no longer has it (decision 291). The most stops both have in the
    /// same order are paired, taking a stop where both have it next and
    /// otherwise passing `old`'s first where that pairs as many; a stop
    /// left over whose station `old` and `new` each call at once has moved
    /// there. So a stop inserted, removed or moved leaves the others where
    /// they were.
    static func stopIndices(from old: [StationID], to new: [StationID]) -> [Int?] {
        // kept[i][j]: how many stops old[i...] and new[j...] keep in order.
        var kept = Array(repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
        for i in old.indices.reversed() {
            for j in new.indices.reversed() {
                kept[i][j] = old[i] == new[j] ? kept[i + 1][j + 1] + 1 : max(kept[i + 1][j], kept[i][j + 1])
            }
        }
        var moved = [Int?](repeating: nil, count: old.count)
        var taken = Set<Int>()
        var (i, j) = (0, 0)
        while i < old.count, j < new.count {
            if old[i] == new[j] {
                moved[i] = j
                taken.insert(j)
                (i, j) = (i + 1, j + 1)
            } else if kept[i + 1][j] >= kept[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        for i in old.indices where moved[i] == nil && old.filter({ $0 == old[i] }).count == 1 {
            let at = new.indices.filter { new[$0] == old[i] }
            if at.count == 1, !taken.contains(at[0]) { moved[i] = at[0] }
        }
        return moved
    }

    /// `routes` of `service` with their stops at their `moved` indices
    /// (``stopIndices(from:to:)``), keeping only those still for a leg the
    /// service takes, in the same order: a path between two stations the
    /// line no longer calls at one after the other goes.
    func movedRoutes(_ routes: [LineRoutePreference], service: Int, by moved: [Int?]) -> [LineRoutePreference] {
        let order = routeOrder(service: service)
        return routes.compactMap { route in
            guard moved.indices.contains(route.from), moved.indices.contains(route.to),
                  let from = moved[route.from], let to = moved[route.to] else { return nil }
            let kept = route.between(from, to)
            return isValidRoute(kept, order: order) ? kept : nil
        }
    }

    /// Whether `route` fits a service of this line whose timetable calls
    /// at the stops of `order` (``routeOrder(service:direction:)``): two
    /// different stops it takes one after the other, the platform one of
    /// the second's, and a walk ending on the platform's edge. Whether
    /// another of the service's preferences is for the same leg is not
    /// checked.
    func isValidRoute(_ route: LineRoutePreference, order: [Int]) -> Bool {
        let adjacent = zip(order, order.dropFirst()).contains { ($0 == route.from && $1 == route.to) || (isRing && $1 == route.from && $0 == route.to) }
        // Decision 1066 (SHINKANSEN-THROUGH): an express run (decision 605)
        // skips stops between its calls, so a leg one of the line's runs
        // drives directly may name its destination platform too.
        let runLeg = !adjacent && hasRuns && runs.contains { run in
            let calls = calls(of: run)
            return zip(calls, calls.dropFirst()).contains { $0 == route.from && $1 == route.to }
        }
        return route.from >= 0 && route.to >= 0 && route.from != route.to
            && stops.indices.contains(route.from) && stops.indices.contains(route.to)
            && route.platform.station == stops[route.to] && (route.platform.edge.networkNumber ?? 0) >= 1
            && route.tracks.allSatisfy({ ($0.edge.networkNumber ?? 0) >= 1 })
            && route.platform.start >= 0 && route.platform.end > route.platform.start
            && (route.tracks.isEmpty || route.tracks.last?.edge == route.platform.edge)
            && route.hasValidAlternates
            && (adjacent || runLeg)
    }
}

extension GameWorld {
    /// Deterministic physical choices for a service leg: each fitting
    /// destination platform alone, then the path to it from each starting
    /// berth, in platform/berth order. Every choice is shared by the service.
    public func lineRouteChoices(_ id: LineID, from: Int, to: Int, pattern: Int? = nil) -> [LineRoutePreference] {
        guard let line = line(id: id), let service = line.service(pattern),
              line.stops.indices.contains(from), line.stops.indices.contains(to) else { return [] }
        let order = line.routeOrder(service: service)
        guard zip(order, order.dropFirst()).contains(where: { ($0 == from && $1 == to) || (line.isRing && $1 == from && $0 == to) }) else { return [] }
        var choices: [LineRoutePreference] = []
        for platform in network.platforms(of: line.stops[to]) {
            choices.append(.init(from: from, to: to, platform: platform))
            for start in berths(of: line.stops[from], length: 0) {
                let position = TrainPosition.onEdge(start.traversal, offset: start.offset)
                for destination in berths(of: platform.station, length: 0) where destination.traversal.edge == platform.edge {
                    guard let edge = network.edge(platform.edge),
                          destination.offset == (destination.traversal.direction == .forward ? platform.end : edge.length - platform.start),
                          let path = trafficPath(from: position, toStation: platform.station, length: 0, berthPenalty: [:], edgePenalty: [:], only: destination, keepingLeft: false) else { continue }
                    let choice = LineRoutePreference(from: from, to: to, tracks: [start.traversal] + path.traversals, platform: platform)
                    if !choices.contains(choice) { choices.append(choice) }
                }
            }
        }
        return choices
    }

    /// Minimum allowance for a detour to a chosen platform when crossover
    /// counts tie (decision 1394). Allow 500 m or 2% of the shortest path,
    /// whichever is greater, regardless of how many switches it passes.
    private static let keepLeftTieDetourFloor = 500 * WorldCoordinate.unitsPerMetre

    /// Resolve the exact walk from the train's current edge, or a route to
    /// an explicitly selected platform. A lost connection, a removed
    /// platform, a wrong facing or insufficient length yields no preference.
    /// No world state or reservation changes during this query.
    func preferredPath(from start: TrainPosition, preference: LineRoutePreference, length: Int64) -> TrainPath? {
        var memo = PathMemo()
        return preferredPath(from: start, preference: preference, length: length, memo: &memo)
    }

    /// ``preferredPath(from:preference:length:)``, with the search to the
    /// platform's berths kept in `memo`.
    func preferredPath(from start: TrainPosition, preference: LineRoutePreference, length: Int64, memo: inout PathMemo) -> TrainPath? {
        let platform = preference.platform
        guard network.platforms.contains(platform), platform.length >= length,
              case .onEdge(let current, let offset) = start,
              isOnNetwork(current, offset: offset), let lastEdge = network.edge(platform.edge) else { return nil }
        if preference.tracks.isEmpty {
            let fitting = Set(berths(of: platform.station, length: length).filter { berth in
                berth.traversal.edge == platform.edge && (berth.traversal.direction == .forward ? berth.offset == platform.end : berth.offset == lastEdge.length - platform.start)
            })
            // HK-LATE-RUNS: the shortest way there (decision 202 §3), unless
            // the way keeping left (or right) takes fewer crossovers: the
            // platform is the line's, the way to it is not, and the shortest
            // one can cross over to the other track of a double line and
            // back, against its traffic, a few metres shorter.
            // Decisions 1322 and 1394: on a tie, allow a small detour to
            // cross at departure. The Sanyo Shinkansen otherwise ran the
            // 56 km from Hakata to Kokura against traffic to save 7.5 m.
            // Switch penalties can add up to much more than that.
            let shortest = path(from: start, toStation: platform.station, length: length, eligible: fitting, memo: &memo)
            guard keepLeft, let shortest,
                  let kept = path(from: start, toStation: platform.station, length: length, eligible: fitting, keepingLeft: true, memo: &memo),
                  kept.traversals != shortest.traversals else { return shortest }
            let keptCrossovers = crossovers(on: kept)
            let shortestCrossovers = crossovers(on: shortest)
            if keptCrossovers < shortestCrossovers { return kept }
            guard keptCrossovers == shortestCrossovers else { return shortest }
            // Compare the difference of nonnegative distances: adding the
            // allowance to the shortest distance could overflow Int64.
            let maxDetour = max(Self.keepLeftTieDetourFloor, shortest.distance / 50)
            return kept.distance - shortest.distance <= maxDetour ? kept : shortest
        }
        // A train returning from a passing place may rejoin later in the
        // same walk. Repeated edges retain their first reachable occurrence.
        for index in preference.tracks.indices where preference.tracks[index] == current {
            let walk = Array(preference.tracks[index...])
            guard walk.allSatisfy({ network.edge($0.edge) != nil }),
                  zip(walk, walk.dropFirst()).allSatisfy({ transitions(after: $0).contains($1) }) else { continue }
            let last = walk.last!
            let end = last.direction == .forward ? platform.end : lastEdge.length - platform.start
            if walk.count == 1, end < offset { continue }
            var distance = -offset
            for run in walk.dropLast() {
                let (sum, overflow) = distance.addingReportingOverflow(network.edge(run.edge)!.length)
                guard !overflow else { return nil }
                distance = sum
            }
            let (total, overflow) = distance.addingReportingOverflow(end)
            guard !overflow, total >= 0 else { return nil }
            return TrainPath(traversals: Array(walk.dropFirst()), end: end == lastEdge.length ? nil : end, distance: total)
        }
        return nil
    }

    /// HK-LATE-RUNS: how many crossovers `path` takes: edges that leave
    /// both their nodes beside another edge, the way the branch of a
    /// turnout does (a crossover between two tracks), rather than as the
    /// one edge on its side of a node.
    func crossovers(on path: TrainPath) -> Int {
        path.traversals.count { traversal in
            guard let edge = network.edge(traversal.edge), edge.from != edge.to else { return false }
            return [edge.from, edge.to].allSatisfy { id in
                guard let node = network.node(id), let end = node.end(of: edge.id) else { return false }
                return node.ends.contains { $0.edge != edge.id && $0.direction.dot(end.direction) > 0 }
            }
        }
    }

    /// Decision 228: the way from `start`, off `preference`'s walk, along
    /// `path` (its way to the call's nearest platform) to where it first
    /// takes a traversal of the walk, and on along the walk to its
    /// platform: a train that leaves another platform than the one the
    /// walk starts from keeps to its line's way from where it meets it.
    /// `nil` when they never meet, or the walk has no tracks.
    func joiningPreferredPath(from start: TrainPosition, preference: LineRoutePreference, length: Int64, along path: TrainPath) -> TrainPath? {
        let platform = preference.platform
        guard !preference.tracks.isEmpty, network.platforms.contains(platform), platform.length >= length,
              case .onEdge(let current, let offset) = start, let currentEdge = network.edge(current.edge),
              let lastEdge = network.edge(platform.edge),
              let meeting = path.traversals.indices.lazy.compactMap({ i in preference.tracks.firstIndex(of: path.traversals[i]).map { (i, $0) } }).first
        else { return nil }
        let traversals = Array(path.traversals[...meeting.0]) + Array(preference.tracks[(meeting.1 + 1)...])
        guard let last = traversals.last else { return nil }
        let end = last.direction == .forward ? platform.end : lastEdge.length - platform.start
        var distance = currentEdge.length - offset
        for traversal in traversals.dropLast() {
            guard let edge = network.edge(traversal.edge) else { return nil }
            distance += edge.length
        }
        return TrainPath(traversals: traversals, end: end == lastEdge.length ? nil : end, distance: distance + end)
    }

    /// The way of `line` from stop `from` to stop `to`: along the leg's
    /// preference among `routes` for a train of `lane` (decision 1304; of
    /// no lane for any trip but a run's), or else the automatic way.
    func linePath(_ line: ServiceLine, from: Int, to: Int, start: TrainPosition, length: Int64, routes: [LineRoutePreference], lane: RunLane? = nil) -> TrainPath? {
        routes.preference(from: from, to: to, lane: lane).flatMap { preferredPath(from: start, preference: $0, length: length) }
            ?? path(from: start, toStation: line.stops[to], length: length)
    }

    /// ``linePath(_:from:to:start:length:routes:lane:)``, with the searches
    /// kept in `memo` (see ``PathMemo``).
    func linePath(_ line: ServiceLine, from: Int, to: Int, start: TrainPosition, length: Int64, routes: [LineRoutePreference], lane: RunLane? = nil, memo: inout PathMemo) -> TrainPath? {
        routes.preference(from: from, to: to, lane: lane).flatMap { preferredPath(from: start, preference: $0, length: length, memo: &memo) }
            ?? path(from: start, toStation: line.stops[to], length: length, memo: &memo)
    }

    /// Match the whole currently running order before using a line's plan:
    /// editing its stops does not attach new legs to an old timetable.
    func routePreference(for train: Train, from: Int, to: Int) -> LineRoutePreference? {
        guard let id = assignedLine(of: train.id), let line = line(id: id) else { return nil }
        return routePreference(for: train, on: line, from: from, to: to)
    }

    /// ``routePreference(for:from:to:)``, the train's line looked up in
    /// `known` (decision 703).
    func routePreference(for train: Train, from: Int, to: Int, known: inout TrainLineIndex) -> LineRoutePreference? {
        guard let index = assignedLineIndex(of: train.id, known: &known) else { return nil }
        return routePreference(for: train, on: lines[index], from: from, to: to)
    }

    /// ``routePreference(for:from:to:known:)``, the train's line looked up
    /// in `paths` and its lane found from the index of the line's runs
    /// kept there (decision 1404).
    func routePreference(for train: Train, from: Int, to: Int, paths: inout PathMemo) -> LineRoutePreference? {
        guard let index = assignedLineIndex(of: train.id, known: &paths.trainLines) else { return nil }
        return routePreference(for: train, on: lines[index], from: from, to: to, paths: &paths)
    }

    /// The route `line`, the line `train` is assigned to, names for the
    /// leg of its timetable.
    func routePreference(for train: Train, on line: ServiceLine, from: Int, to: Int) -> LineRoutePreference? {
        routePreference(for: train, on: line, from: from, to: to, lane: { line.lane(calling: $0) })
    }

    /// ``routePreference(for:on:from:to:)``, the train's lane found from
    /// the index of the line's runs kept in `paths` (decision 1404, see
    /// ``ServiceLine/lane(calling:index:)``) rather than by going through
    /// every run: the same lane, so the same preference.
    func routePreference(for train: Train, on line: ServiceLine, from: Int, to: Int, paths: inout PathMemo) -> LineRoutePreference? {
        routePreference(for: train, on: line, from: from, to: to, lane: { line.lane(calling: $0, index: paths.runIndex(of: line)) })
    }

    /// ``routePreference(for:on:from:to:)``, with `lane` giving the lane of
    /// the line's runs that call at a list of stops: asked only for a leg
    /// that has a lane's preference.
    private func routePreference(for train: Train, on line: ServiceLine, from: Int, to: Int, lane: ([Int]) -> RunLane?) -> LineRoutePreference? {
        // Decision 133: a run's calls are the line's stops one way, each
        // once, so its legs are the line's.
        // Decision 1304: the leg's preference for the lane of the run the
        // train is on (``ServiceLine/lane(calling:)``).
        if line.hasRuns {
            guard let order = runOrder(of: train, on: line), order.indices.contains(from), order.indices.contains(to) else { return nil }
            return line.routePreferences.preference(from: order[from], to: order[to]) { lane(order) }
        }
        guard let stream = line.dispatchStream(of: train.id), !line.routes(ofService: stream.service).isEmpty,
              let order = routeOrder(of: train, on: line, stream: stream), order.indices.contains(from), order.indices.contains(to) else { return nil }
        return line.routes(ofService: stream.service).preference(from: order[from], to: order[to])
    }

    /// Decision 1038: ``routePreference(for:on:from:to:)`` of each leg of
    /// `train`'s timetable, from each call to the next (the last to the
    /// first), its calls' order in `line` worked out once rather than once
    /// a leg: neither order reads the leg.
    func legRoutePreferences(for train: Train, on line: ServiceLine) -> [LineRoutePreference?] {
        legRoutePreferences(for: train, on: line, lane: { line.lane(calling: $0) })
    }

    /// ``legRoutePreferences(for:on:)``, the train's lane found from the
    /// index of the line's runs kept in `paths` (decision 1404, see
    /// ``ServiceLine/lane(calling:index:)``): the same lane, so the same
    /// preferences.
    func legRoutePreferences(for train: Train, on line: ServiceLine, paths: inout PathMemo) -> [LineRoutePreference?] {
        legRoutePreferences(for: train, on: line, lane: { line.lane(calling: $0, index: paths.runIndex(of: line)) })
    }

    /// ``legRoutePreferences(for:on:)``, with `found` giving the lane of
    /// the line's runs that call at a list of stops: asked at most once,
    /// and only when a leg has a lane's preference.
    private func legRoutePreferences(for train: Train, on line: ServiceLine, lane found: ([Int]) -> RunLane?) -> [LineRoutePreference?] {
        let count = train.timetable.count
        let legs = train.timetable.indices.map { ($0, ($0 + 1) % count) }
        if line.hasRuns {
            guard let order = runOrder(of: train, on: line) else { return legs.map { _ in nil } }
            // Decision 1304: the train's lane, worked out at most once.
            var lane: RunLane??
            return legs.map { from, to in
                guard order.indices.contains(from), order.indices.contains(to) else { return nil }
                return line.routePreferences.preference(from: order[from], to: order[to]) {
                    if lane == nil { lane = .some(found(order)) }
                    return lane ?? nil
                }
            }
        }
        guard let stream = line.dispatchStream(of: train.id), !line.routes(ofService: stream.service).isEmpty,
              let order = routeOrder(of: train, on: line, stream: stream) else { return legs.map { _ in nil } }
        let routes = line.routes(ofService: stream.service)
        return legs.map { from, to in
            order.indices.contains(from) && order.indices.contains(to) ? routes.preference(from: order[from], to: order[to]) : nil
        }
    }

    /// The indices, in `line`'s stops, of the calls of `train`'s timetable
    /// when it is a trip of `stream` as the line runs it now: the round
    /// trip from the service's first call, or with ``flexDispatch``
    /// (decision 172) from its last, or on a ring from any of its stops
    /// round to the first (decision 364; or round to it again, as such a
    /// trip went before); `nil` for any other timetable.
    private func routeOrder(of train: Train, on line: ServiceLine, stream: DispatchStream) -> [Int]? {
        let stations = train.timetable.map(\.station)
        var orders = [line.routeOrder(service: stream.service, direction: stream.direction ?? .inner)]
        if flexDispatch {
            if line.isRing {
                // Decision 364: round to the first stop and a lap on; a
                // whole lap from another stop is a trip sent out before.
                let way = stream.direction ?? .inner
                orders += line.stops.indices.dropFirst().flatMap { [line.ringCallsToFirst(way, from: $0), line.ringCalls(way, from: $0)] }
            } else {
                let back = Array(line.calls(ofService: stream.service).reversed())
                orders.append(back + back.dropLast().reversed())
            }
        }
        return orders.first { $0.map { line.stops[$0] } == stations }
    }

    /// The indices, in `line`'s stops, of the calls of `train`'s timetable
    /// on a line with runs (decision 133), or `nil` when one is not the
    /// line's.
    func runOrder(of train: Train, on line: ServiceLine) -> [Int]? {
        let order = train.timetable.compactMap { stop in line.stops.firstIndex(of: stop.station) }
        return order.count == train.timetable.count && !order.isEmpty ? order : nil
    }

    func hasRoutePreferences(_ train: Train) -> Bool {
        guard let id = assignedLine(of: train.id), let line = line(id: id) else { return false }
        return hasRoutePreferences(train, on: line)
    }

    /// ``hasRoutePreferences(_:)``, the train's line looked up in `known`
    /// (decision 703).
    func hasRoutePreferences(_ train: Train, known: inout TrainLineIndex) -> Bool {
        guard let index = assignedLineIndex(of: train.id, known: &known) else { return false }
        return hasRoutePreferences(train, on: lines[index])
    }

    /// Whether `line`, the line `train` is assigned to, has a route for
    /// its timetable.
    func hasRoutePreferences(_ train: Train, on line: ServiceLine) -> Bool {
        if line.hasRuns {
            return !line.routePreferences.isEmpty && runOrder(of: train, on: line) != nil
        }
        guard let stream = line.dispatchStream(of: train.id), !line.routes(ofService: stream.service).isEmpty else { return false }
        return routeOrder(of: train, on: line, stream: stream) != nil
    }

    /// Source dispatch plans describe one directed run. A shared physical
    /// plan's out-and-back timetable is matched one run at a time.
    func preferredTrafficCommon(_ a: TrafficService, _ b: TrafficService) -> [[(ai: Int, bi: Int)]] {
        preferredTrafficCommon(a, Self.trafficRuns(a), b, Self.trafficRuns(b))
    }

    /// A service's directed runs (split where it reverses at a call), and
    /// in each the first point at each of its stations: what
    /// ``preferredTrafficCommon(_:_:)`` matches by. Decision 878, later
    /// (TICK-TAIWAN): worked out once for each service, not again for
    /// every pair and searched point by point.
    struct TrafficRuns {
        var ranges: [Range<Int>]
        var first: [[StationID: Int]]
    }

    static func trafficRuns(_ service: TrafficService) -> TrafficRuns {
        var ranges: [Range<Int>] = [], start = 0
        for i in service.points.indices where i > 0 && i + 1 < service.points.count {
            let point = service.points[i]
            if point.calls && service.train.timetable[point.stop].reverses {
                ranges.append(start..<(i + 1)); start = i
            }
        }
        ranges.append(start..<service.points.count)
        return TrafficRuns(ranges: ranges, first: ranges.map { range in
            range.reversed().reduce(into: [StationID: Int]()) { $0[service.points[$1].station] = $1 }
        })
    }

    func preferredTrafficCommon(_ a: TrafficService, _ ar: TrafficRuns, _ b: TrafficService, _ br: TrafficRuns) -> [[(ai: Int, bi: Int)]] {
        var sequences: [[(ai: Int, bi: Int)]] = []
        for x in ar.first {
            for y in br.ranges {
                let common = y.compactMap { j in x[b.points[j].station].map { (ai: $0, bi: j) } }
                if common.count >= 2 && zip(common, common.dropFirst()).allSatisfy({ $0.ai < $1.ai }) { sequences.append(common) }
            }
        }
        return sequences
    }

    /// Different station platforms can share the same corridor beyond a
    /// turnout. Compare positive head stretches and their actual directions.
    func preferredTrafficSharesCorridor(_ a: TrafficService, from ai: Int, to aj: Int, _ b: TrafficService, from bi: Int, to bj: Int) -> Bool {
        let x = preferredTrafficStretches(a, ai, aj), y = preferredTrafficStretches(b, bi, bj)
        return Self.trafficStretchesOverlap(x, y)
    }

    /// ``preferredTrafficSharesCorridor(_:from:to:_:from:to:)`` of the
    /// plan's services at `ia` and `ib`, each one's stretches between two
    /// of its points kept in the plan (decision 878, later: TICK-TAIWAN).
    /// They read the service's train and its points' stations, stops,
    /// calls and berths, which anchoring never moves (it moves times), so
    /// they hold for the whole plan; the pairs of a busy line asked them
    /// of the same two points again for each other service.
    func preferredTrafficSharesCorridor(_ plan: inout TrafficPlan, _ ia: Int, from ai: Int, to aj: Int, _ ib: Int, from bi: Int, to bj: Int) -> Bool {
        let x = preferredTrafficStretches(&plan, ia, ai, aj), y = preferredTrafficStretches(&plan, ib, bi, bj)
        return Self.trafficStretchesOverlap(x, y)
    }

    static func trafficStretchesOverlap(_ x: [TrackStretch], _ y: [TrackStretch]) -> Bool {
        x.contains { p in y.contains { q in p.traversal == q.traversal && p.from < q.to && q.from < p.to } }
    }

    func preferredTrafficStretches(_ plan: inout TrafficPlan, _ s: Int, _ i: Int, _ j: Int) -> [TrackStretch] {
        let key = TrafficCorridorKey(train: plan.services[s].train.id, from: i, to: j)
        if let kept = plan.corridors[key] { return kept }
        // Decision 1199 (TICK-PERF): look up by physical corridor spec shared
        // across all trains and persisted across plan rebuilds in `TrafficParts`.
        let p = plan.services[s].points[i], q = plan.services[s].points[j]
        let reverses = p.calls && plan.services[s].train.timetable[p.stop].reverses
        let preference = q.stop > 0 ? routePreference(for: plan.services[s].train, from: q.stop - 1, to: q.stop) : nil
        let spec = TrafficCorridorSpec(fromBerth: p.berth, reverses: reverses, toStation: q.station, toBerth: q.berth,
                                       length: plan.services[s].train.length, preference: preference)
        if let kept = plan.corridorSpecs[spec] {
            plan.corridors[key] = kept
            return kept
        }
        let stretches = preferredTrafficStretches(plan.services[s], i, j)
        plan.corridorSpecs[spec] = stretches
        plan.corridors[key] = stretches
        return stretches
    }

    /// The positive head stretches of `service` from its point `i` to its
    /// point `j`, as the corridor test compares them.
    func preferredTrafficStretches(_ service: TrafficService, _ i: Int, _ j: Int) -> [TrackStretch] {
        let p = service.points[i], q = service.points[j]
        var start = TrainPlacement(position: .onEdge(p.berth.traversal, offset: p.berth.offset), trailEdges: [], length: service.train.length)
        if p.calls && service.train.timetable[p.stop].reverses { start = turnedRound(start) }
        guard let path = preferredTrafficPath(service, to: q, from: start.position, berth: q.berth)
            ?? trafficPath(from: start.position, toStation: q.station, length: service.train.length, berthPenalty: [:], edgePenalty: [:], only: q.berth) else { return [] }
        return trafficStretches(from: start.position, along: path).filter { $0.to > $0.from }
    }

    func plannedPath(for train: Train, from start: TrainPosition, departing stop: Int, to next: Int) -> TrainPath? {
        routePreference(for: train, from: stop, to: next).flatMap { preferredPath(from: start, preference: $0, length: train.length) }
            ?? path(from: start, toStation: train.timetable[next].station, length: train.length)
    }

    /// Like ``goingOn(_:)``, facing the way it goes on: turned round in a
    /// dead-end passing berth (see ``passingContinuation(from:to:)``), as
    /// the independent model's `goOn` has it.
    func preferredGoingOn(_ train: Train) -> Train? {
        guard isAtPassingPlace(train), case .travellingToStop(let stop, _)? = train.execution, stop > 0, let place = train.placement,
              let route = routePreference(for: train, from: stop - 1, to: stop),
              let start = passingContinuation(from: place, to: train.timetable[stop].station)?.start,
              let path = preferredPath(from: start.position, preference: route, length: train.length), path.distance > 0 else { return nil }
        var candidate = train
        candidate.position = start.position
        candidate.trailEdges = start.trailEdges
        follow(path, &candidate)
        let fastest = run(of: candidate, length: path.distance)
        candidate.times?.run = fastest
        return candidate
    }

    /// Rank physically usable preferences before duration when choosing a
    /// journey's initial berth/facing. Automatic legs keep the old ties.
    func matchedRoutes(_ journey: LineJourney, routes: [LineRoutePreference], start: TrainPlacement) -> Int {
        guard !routes.isEmpty else { return 0 }
        var place = start, count = 0
        for (index, leg) in journey.legs.enumerated() {
            if !journey.isRing && (index == journey.legs.count / 2 || journey.intermediateTurnbacks.contains(index)) { place = turnedRound(place) }
            // Decision 1304: a journey is no run's, so of no lane.
            if let preference = routes.preference(from: leg.from, to: leg.to),
               preferredPath(from: place.position, preference: preference, length: place.length) == leg.path { count += 1 }
            place = placement(place, after: leg.path)
        }
        return count
    }

    /// Cut a shared physical leg at an intermediate nominal station. This
    /// retains the prescribed corridor in the station moves table; a
    /// different passing berth still uses V1's local alternative search.
    func preferredTrafficPath(_ service: TrafficService, to point: TrafficPoint, from start: TrainPosition, berth: Berth) -> TrainPath? {
        guard point.stop > 0, let route = routePreference(for: service.train, from: point.stop - 1, to: point.stop), !route.tracks.isEmpty,
              let index = route.tracks.firstIndex(of: berth.traversal),
              let platform = network.platforms(of: point.station).first(where: { p in
                  guard p.edge == berth.traversal.edge, let edge = network.edge(p.edge) else { return false }
                  return berth.offset == (berth.traversal.direction == .forward ? p.end : edge.length - p.start)
              }) else { return nil }
        let partial = LineRoutePreference(from: route.from, to: route.to, tracks: Array(route.tracks[...index]), platform: platform, lane: route.lane)
        return preferredPath(from: start, preference: partial, length: service.train.length)
    }
}
