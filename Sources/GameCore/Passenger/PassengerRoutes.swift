// Passenger service paths (Phase 5C, first part of 5F). The Ci global OD
// dispatch cache stores a first ride or transfer link per origin/destination;
// `metroExpandODDispatchPath` follows those links to the destination. Here
// the graph uses GameWorld's existing physical LineJourney and capacity-aware
// lineHeadway queries, so it needs no second service planner or save field.
// A change to the network or service is visible on the next query.

/// One uninterrupted ride in a passenger's planned path.
public struct PassengerRouteLeg: Hashable, Sendable {
    public let line: LineID
    /// `nil` for the line's own service; otherwise its pattern index.
    public let pattern: Int?
    public let direction: LineDirection
    public let from: StationID
    public let to: StationID
    /// Actual running seconds from the service's ``LineJourney`` plus
    /// intermediate station dwells. No rounding is done per track segment.
    public let rideSeconds: Int64
}

/// A route between stations, with whole-minute costs. Consecutive legs meet
/// at the same station, or the next leg starts at a station a short walk
/// away (see ``GameWorld/walkingTransfer(from:to:)`` and
/// ``PassengerTransferTier``).
public struct PassengerRoute: Hashable, Sendable {
    public let legs: [PassengerRouteLeg]
    public let rideMinutes: Int64
    public let waitMinutes: Int64
    /// The changes' transfer penalties (see
    /// ``PassengerTransferTier/penaltySeconds``), rounded up to whole
    /// minutes.
    public var transferMinutes: Int64 { passengerMinutesRoundingUp(transferSeconds, by: GameTime.secondsPerMinute) }
    /// The walks between stations, rounded up to whole minutes.
    public var walkMinutes: Int64 { passengerMinutesRoundingUp(walkSeconds, by: GameTime.secondsPerMinute) }
    let transferSeconds: Int64
    let walkSeconds: Int64

    public var totalMinutes: Int64 { rideMinutes + waitMinutes + transferMinutes + walkMinutes }
    fileprivate var totalSeconds: Int64 {
        legs.reduce(0) { $0 + $1.rideSeconds } + waitMinutes * GameTime.secondsPerMinute + transferSeconds + walkSeconds
    }
    public var transfers: Int {
        zip(legs, legs.dropFirst()).reduce(0) { $0 + ($1.0.line == $1.1.line && $1.0.to == $1.1.from ? 0 : 1) }
    }
}

/// One OD group's passengers assigned to a route. A zero count keeps the
/// route visible when the group is smaller than the number of choices.
public struct PassengerRouteAllocation: Hashable, Sendable {
    public let route: PassengerRoute
    public let count: Int64
}

struct PassengerRouteChoice: Equatable {
    let route: PassengerRoute
    let weight: Int64

    /// How many minutes more than the fastest route, which takes `fastest`,
    /// a choice may take: five, or half as many again.
    static func allowance(fastest: Int64) -> Int64 { max(5, fastest / 2) }
}

private struct PassengerRouteOrderLeg: Equatable {
    let line: LineID
    let from: StationID
    let to: StationID
}

private func passengerRouteOrderPrecedes(_ lhs: [PassengerRouteOrderLeg], _ rhs: [PassengerRouteOrderLeg]) -> Bool {
    for (left, right) in zip(lhs, rhs) where left != right {
        if left.line.rawValue != right.line.rawValue { return left.line.rawValue < right.line.rawValue }
        if left.from.rawValue != right.from.rawValue { return left.from.rawValue < right.from.rawValue }
        return left.to.rawValue < right.to.rawValue
    }
    return lhs.count < rhs.count
}

func passengerRoutePrecedes(_ lhs: PassengerRoute, _ rhs: PassengerRoute) -> Bool {
    if lhs.totalMinutes != rhs.totalMinutes { return lhs.totalMinutes < rhs.totalMinutes }
    if lhs.transfers != rhs.transfers { return lhs.transfers < rhs.transfers }
    if lhs.totalSeconds != rhs.totalSeconds { return lhs.totalSeconds < rhs.totalSeconds }
    let left = lhs.legs.map { PassengerRouteOrderLeg(line: $0.line, from: $0.from, to: $0.to) }
    let right = rhs.legs.map { PassengerRouteOrderLeg(line: $0.line, from: $0.from, to: $0.to) }
    return passengerRouteOrderPrecedes(left, right)
}

func passengerMinutesRoundingUp(_ value: Int64, by divisor: Int64) -> Int64 {
    guard value > 0 else { return 0 }
    return 1 + (value - 1) / divisor
}

struct PassengerRideEdge: Hashable {
    let line: Int
    let from: Int
    let to: Int
    let direction: Int

    /// A fixed order of edges, to break ties without the order of a set.
    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        (lhs.line, lhs.from, lhs.to, lhs.direction) < (rhs.line, rhs.from, rhs.to, rhs.direction)
    }
}

struct PassengerRouteNode: Hashable, Comparable {
    let line: Int
    let stop: Int
    let direction: Int

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.line != rhs.line { return lhs.line < rhs.line }
        if lhs.stop != rhs.stop { return lhs.stop < rhs.stop }
        return lhs.direction > rhs.direction
    }
}

struct PassengerRouteGraph: Equatable {
    struct ServicePath: Equatable {
        let line: LineID
        let pattern: Int?
        let direction: LineDirection
        let stations: [StationID]
        let runSeconds: [Int64]
        let headway: Int64
        let isRing: Bool
        /// Passengers its trains carry a day each way (see
        /// ``PassengerCrowding``); 0 for a hand-built graph.
        var dailyCapacity: Int64 = 0
        /// Seconds its trains stay at a call between its ends (decision
        /// 207, ``LineJourney/dwellSeconds``).
        var dwellSeconds: Int64 = GameWorld.defaultDwellSeconds
        /// Decision 912: the platform its trains stand at at each call when
        /// its line names one (``GameWorld/designatedPlatform(of:service:direction:stop:)``);
        /// empty when it names none.
        var platforms: [TrackPlatform?] = []

        func at(_ platforms: [TrackPlatform?]) -> ServicePath {
            var path = self
            path.platforms = platforms.contains { $0 != nil } ? platforms : []
            return path
        }

        /// The platform of call `stop`, if named.
        func platform(_ stop: Int) -> TrackPlatform? {
            platforms.indices.contains(stop) ? platforms[stop] : nil
        }
    }

    typealias Walk = PassengerWalk

    let paths: [ServicePath]
    let stopsAt: [StationID: [PassengerRouteNode]]
    /// From each open served station, the other open served stations a walk
    /// away, by ascending station.
    let walks: [StationID: [Walk]]
    /// Served stations where nobody boards, alights or changes (see
    /// ``StationOperationMode/closed``): trains run through them.
    let closed: Set<StationID>
    /// Decision 912: the change between each two named platforms of one
    /// station that two calls of different lines stand at.
    let platformChanges: [PlatformPair: PlatformChange]
    /// The same, in arrays for ``PassengerRouteSearch``.
    let lookup: Lookup

    struct PlatformPair: Hashable {
        let from: TrackPlatform
        let to: TrackPlatform
    }

    /// The graph's served stations numbered from 0 in the order the paths
    /// first call at them, and what a search asks of each: its calls, its
    /// walks and whether it is closed; and each call's station.
    struct Lookup {
        struct Walk {
            let seconds: Int64
            let penalty: Int64
            let slot: Int
        }

        var slot: [StationID: Int] = [:]
        /// The number of each path's first call; a call's number is its
        /// path's plus its stop.
        var firstNode: [Int] = []
        var nodeSlot: [Int] = []
        var calls: [[PassengerRouteNode]] = []
        var walks: [[Walk]] = []
        var closed: [Bool] = []
        /// Decision 912: each call's named platform.
        var platform: [TrackPlatform?] = []
        var changes: [PlatformPair: PlatformChange] = [:]

        init(paths: [ServicePath], stopsAt: [StationID: [PassengerRouteNode]],
             walks: [StationID: [PassengerWalk]], closed: Set<StationID>,
             changes: [PlatformPair: PlatformChange] = [:]) {
            self.changes = changes
            var stations: [StationID] = []
            for path in paths {
                firstNode.append(nodeSlot.count)
                for (stop, station) in path.stations.enumerated() {
                    platform.append(path.platform(stop))
                    if slot[station] == nil {
                        slot[station] = stations.count
                        stations.append(station)
                    }
                    nodeSlot.append(slot[station]!)
                }
            }
            calls = stations.map { stopsAt[$0] ?? [] }
            self.closed = stations.map { closed.contains($0) }
            self.walks = stations.map { station in
                (walks[station] ?? []).compactMap { walk in
                    slot[walk.to].map { Walk(seconds: walk.seconds, penalty: walk.tier.penaltySeconds, slot: $0) }
                }
            }
        }
    }

    /// The calls are derived from the paths.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.paths == rhs.paths && lhs.walks == rhs.walks && lhs.closed == rhs.closed
            && lhs.platformChanges == rhs.platformChanges
    }

    init(paths: [ServicePath], walks: [StationID: [Walk]] = [:], closed: Set<StationID> = [],
         platformChanges: [PlatformPair: PlatformChange] = [:]) {
        var included: [ServicePath] = []
        var calls: [StationID: [PassengerRouteNode]] = [:]
        for path in paths {
            Self.add(path, to: &included, calls: &calls)
        }
        self.paths = included
        stopsAt = calls
        self.walks = walks
        self.closed = closed
        self.platformChanges = platformChanges
        lookup = Lookup(paths: included, stopsAt: calls, walks: walks, closed: closed, changes: platformChanges)
    }

    /// The graph of `world` at its clock's time, or at `time` (decision
    /// 470: the graph a call of ``GameWorld/advance(ticks:)`` will plan on
    /// when the service levels change during it), or each line at the time
    /// `lineTime` gives it (decision 551, continued).
    init(world: GameWorld, at time: GameTime? = nil, lineTime: ((ServiceLine) -> GameTime)? = nil) {
        var included: [ServicePath] = []
        var calls: [StationID: [PassengerRouteNode]] = [:]
        for line in world.lines where !line.isFreight {
            guard let level = world.serviceLevel(of: line, at: lineTime?(line) ?? time ?? world.clock.now) else { continue }
            // What `lineHeadway` and `lineJourney` give for each service,
            // driving each service once: a service's plan depends on its
            // own and the earlier services' round trips and capacities.
            let journeys = (0..<line.serviceCount).map { world.journey(of: line, service: $0) }
            let capacities = world.capacityProfiles(of: line, journeys: journeys)
            for service in 0..<line.serviceCount {
                let pattern = service == 0 ? nil : service - 1
                func platforms(_ stops: [Int], _ direction: LineDirection) -> [TrackPlatform?] {
                    stops.map { world.designatedPlatform(of: line, service: service, direction: direction, stop: $0) }
                }
                let plans = line.services(at: level, roundTrips: journeys.prefix(service + 1).map { $0?.roundTripMinutes },
                                          capacities: Array(capacities.prefix(service + 1))).plans
                guard let headway = plans[service]?.headway, let journey = journeys[service] else { continue }
                let assigned = line.trains(ofService: service).compactMap { world.train(id: $0)?.capacity }.max()
                let anyTrain = (line.trains + line.patterns.flatMap(\.trains)).compactMap { world.train(id: $0)?.capacity }.max()
                let capacity = PassengerCrowding.dailyCapacity(
                    window: line.window, day: world.serviceDay,
                    capacity: assigned ?? anyTrain ?? PassengerCrowding.defaultTrainCapacity
                ) { level in
                    line.services(at: level, roundTrips: journeys.prefix(service + 1).map { $0?.roundTripMinutes },
                                  capacities: Array(capacities.prefix(service + 1))).plans[service]?.headway
                }
                if line.isRing, line.hasRuns {
                    // Decision 535: a ring with runs rides, each way round,
                    // a lap from each stop whole laps start at and the arcs
                    // of the other runs (``ServiceLine/ringRunPaths(way:)``),
                    // each leg as the way's lap drives it.
                    let count = line.stops.count
                    for direction in [RingDirection.inner, .outer] {
                        guard let lap = direction == .inner ? journey : world.journey(of: line, service: service, direction: .outer),
                              lap.legs.count == count else { continue }
                        let seconds = lap.legs.map(\.seconds)
                        let way: LineDirection = direction == .inner ? .outbound : .inbound
                        let step = direction == .inner ? 1 : count - 1
                        func stations(from stop: Int, legs: Int) -> [StationID] {
                            (0...legs).map { line.stops[(stop + $0 * step) % count] }
                        }
                        func legSeconds(from place: Int, legs: Int) -> [Int64] {
                            (0..<legs).map { seconds[(place + $0) % count] }
                        }
                        let (laps, arcs) = line.ringRunPaths(way: direction)
                        func stops(from stop: Int, legs: Int) -> [Int] {
                            (0...legs).map { (stop + $0 * step) % count }
                        }
                        for start in laps {
                            Self.add(ServicePath(line: line.id, pattern: nil, direction: way, stations: stations(from: start, legs: count),
                                                 runSeconds: legSeconds(from: line.ringPlace(of: start, way: direction), legs: count),
                                                 headway: headway, isRing: true, dailyCapacity: capacity, dwellSeconds: lap.dwellSeconds)
                                        .at(platforms(stops(from: start, legs: count), way)),
                                     to: &included, calls: &calls)
                        }
                        for arc in arcs {
                            let first = direction == .inner ? arc.start : (count - arc.start) % count
                            Self.add(ServicePath(line: line.id, pattern: nil, direction: way, stations: stations(from: first, legs: arc.legs),
                                                 runSeconds: legSeconds(from: arc.start, legs: arc.legs),
                                                 headway: headway, isRing: false, dailyCapacity: capacity, dwellSeconds: lap.dwellSeconds)
                                        .at(platforms(stops(from: first, legs: arc.legs), way)),
                                     to: &included, calls: &calls)
                        }
                    }
                } else if line.isRing {
                    for direction in [RingDirection.inner, .outer] where line.ringWayRuns(direction) {
                        guard let lap = direction == .inner ? journey : world.journey(of: line, service: service, direction: .outer) else { continue }
                        let stationIDs = line.ringCalls(direction).map { line.stops[$0] }
                        let way: LineDirection = direction == .inner ? .outbound : .inbound
                        let path = ServicePath(line: line.id, pattern: nil,
                                               direction: way,
                                               stations: stationIDs, runSeconds: lap.legs.map(\.seconds),
                                               headway: headway, isRing: true, dailyCapacity: capacity, dwellSeconds: lap.dwellSeconds)
                            .at(platforms(line.ringCalls(direction), way))
                        Self.add(path, to: &included, calls: &calls)
                    }
                } else if line.hasRuns {
                    // Decision 149: a line with runs (its own service only,
                    // calling at every stop) rides only the stretches its
                    // runs go, each way.
                    let count = line.stops.count
                    let out = Array(journey.legs.prefix(count - 1).map(\.seconds))
                    let back = Array(journey.legs.suffix(count - 1).map(\.seconds))
                    // A leg between each pair of stops each way.
                    guard out.count == count - 1, back.count == count - 1 else { continue }
                    // Decision 1101: only the stops some run going that
                    // way calls at; a ride runs on past those every run
                    // passes, its time the legs' between.
                    for stretch in line.runStretchCalls(outbound: true) {
                        Self.add(ServicePath(line: line.id, pattern: nil, direction: .outbound,
                                             stations: stretch.map { line.stops[$0] },
                                             runSeconds: zip(stretch, stretch.dropFirst()).map { out[$0..<$1].reduce(0, +) },
                                             headway: headway, isRing: false, dailyCapacity: capacity, dwellSeconds: journey.dwellSeconds)
                                    .at(platforms(stretch, .outbound)),
                                 to: &included, calls: &calls)
                    }
                    for stretch in line.runStretchCalls(outbound: false) {
                        // Back from the stretch's last stop to its first:
                        // the legs back are in the reversed order.
                        let going = Array(stretch.reversed())
                        Self.add(ServicePath(line: line.id, pattern: nil, direction: .inbound,
                                             stations: going.map { line.stops[$0] },
                                             runSeconds: zip(going, going.dropFirst()).map { back[(count - 1 - $0)..<(count - 1 - $1)].reduce(0, +) },
                                             headway: headway, isRing: false, dailyCapacity: capacity, dwellSeconds: journey.dwellSeconds)
                                    .at(platforms(going, .inbound)),
                                 to: &included, calls: &calls)
                    }
                } else {
                    let callIndices = line.calls(ofService: service)
                    let half = callIndices.count - 1
                    let forward = ServicePath(line: line.id, pattern: pattern, direction: .outbound,
                                              stations: callIndices.map { line.stops[$0] },
                                              runSeconds: Array(journey.legs.prefix(half).map(\.seconds)),
                                              headway: headway, isRing: false, dailyCapacity: capacity, dwellSeconds: journey.dwellSeconds)
                        .at(platforms(callIndices, .outbound))
                    let backward = ServicePath(line: line.id, pattern: pattern, direction: .inbound,
                                               stations: callIndices.reversed().map { line.stops[$0] },
                                               runSeconds: Array(journey.legs.suffix(half).map(\.seconds)),
                                               headway: headway, isRing: false, dailyCapacity: capacity, dwellSeconds: journey.dwellSeconds)
                        .at(platforms(callIndices.reversed(), .inbound))
                    Self.add(forward, to: &included, calls: &calls)
                    Self.add(backward, to: &included, calls: &calls)
                }
            }
        }
        paths = included
        stopsAt = calls
        var walks: [StationID: [Walk]] = [:]
        let served = world.stations.filter { calls[$0.id] != nil }.sorted { $0.id < $1.id }
        closed = Set(served.filter { !$0.operationMode.allowsService }.map(\.id))
        let open = served.filter(\.operationMode.allowsService)
        for from in open {
            for to in open where to.id != from.id {
                if let walk = PassengerWalk(from: from.point, to: to.point, station: to.id,
                                            linked: world.areLinkedForTransfer(from.id, to.id)) {
                    walks[from.id, default: []].append(walk)
                }
            }
        }
        self.walks = walks
        // Decision 912: the changes between the named platforms that calls
        // of two different lines stand at, at each station.
        var changes: [PlatformPair: PlatformChange] = [:]
        for nodes in calls.values {
            let named = nodes.compactMap { node in included[node.line].platform(node.stop).map { (included[node.line].line, $0) } }
            for (lineA, a) in named {
                for (lineB, b) in named where lineA != lineB {
                    let pair = PlatformPair(from: a, to: b)
                    guard changes[pair] == nil else { continue }
                    changes[pair] = world.platformChange(from: a, to: b) ?? .unknown
                }
            }
        }
        platformChanges = changes
        lookup = Lookup(paths: included, stopsAt: calls, walks: walks, closed: closed, changes: changes)
    }

    private static func add(_ path: ServicePath, to paths: inout [ServicePath], calls: inout [StationID: [PassengerRouteNode]]) {
        let index = paths.count
        paths.append(path)
        for (stop, station) in path.stations.enumerated() {
            calls[station, default: []].append(PassengerRouteNode(line: index, stop: stop,
                                                                    direction: path.direction == .outbound ? 1 : -1))
        }
    }

    /// The cheapest route from `origin` to `destination` with the rides in
    /// `forbidden` banned (one no ride is bans nothing): a
    /// ``PassengerRouteSearch`` asked once.
    func shortest(from origin: StationID, to destination: StationID, banning forbidden: Set<PassengerRideEdge>) -> (PassengerRoute, [PassengerRideEdge])? {
        guard let from = lookup.slot[origin], let to = lookup.slot[destination] else { return nil }
        let moves = PassengerRouteMoves(self)
        var search = PassengerRouteSearch(moves)
        search.restart(from: from, banning: forbidden.compactMap(call(leftBy:)))
        return search.way(to: to).map { way in
            (moves.route(of: way), moves.rides(of: way).map { call in
                let path = Int(moves.path[call]), stop = moves.stop(of: call)
                return PassengerRideEdge(line: path, from: stop, to: stop + 1, direction: paths[path].direction == .outbound ? 1 : -1)
            })
        }
    }

    /// The call, by number, that the ride `edge` leaves, if it is one.
    private func call(leftBy edge: PassengerRideEdge) -> Int? {
        guard paths.indices.contains(edge.line), edge.to == edge.from + 1, paths[edge.line].stations.indices.contains(edge.to),
              edge.from >= 0, edge.direction == (paths[edge.line].direction == .outbound ? 1 : -1) else { return nil }
        return lookup.firstNode[edge.line] + edge.from
    }
}

extension GameWorld {
    /// How far apart two stations may stand, at most, for passengers to walk
    /// between them to change trains (strictly less):
    /// ``PassengerTransferRules/maximumWalkMetres``.
    public static var walkingTransferMetres: Int64 { PassengerTransferRules.maximumWalkMetres }

    /// The walk from station `origin` to `destination`, another station
    /// less than ``walkingTransferMetres`` away or in its transfer group
    /// (decision 81): its time at the reference's 5 km/h and its transfer
    /// tier (see ``PassengerWalk``). `nil` for the same station, a station
    /// that does not exist, or one too far away and not in its group. The stations' operation modes are not read: the route
    /// graph walks only between open stations, and a journey's walk to or
    /// from a closed one is ended where it is served.
    public func walkingTransfer(from origin: StationID, to destination: StationID) -> PassengerWalk? {
        guard origin != destination, let from = station(id: origin), let to = station(id: destination) else { return nil }
        return PassengerWalk(from: from.point, to: to.point, station: destination,
                             linked: areLinkedForTransfer(origin, destination))
    }

    /// Whether a journey may go on from `previous` to `next`: from the same
    /// station, or by a walk to a station near by.
    func connects(_ previous: PassengerJourneyLeg, to next: PassengerJourneyLeg) -> Bool {
        previous.to == next.from || walkingTransfer(from: previous.to, to: next.from) != nil
    }

    /// Up to three distinct service paths between two stations, in ascending
    /// whole-minute cost. Ties prefer fewer transfers, then lower unrounded
    /// seconds, then the line and stop order. The graph uses lines with service
    /// planned at the current
    /// minute; it is derived anew when queried. Network passenger demand
    /// stores its chosen route as a journey; legacy direct demand continues
    /// to use `passengerTrip`.
    public func passengerRoutes(from origin: StationID, to destination: StationID, limit: Int = 3) -> [PassengerRoute] {
        passengerRoutes(from: origin, to: destination, limit: limit, graph: nil)
    }

    /// The same, on `graph` when given: a graph derived from this world at
    /// this minute, shared by every pair of one passenger plan.
    func passengerRoutes(from origin: StationID, to destination: StationID, limit: Int = 3,
                         graph shared: PassengerRouteGraph?) -> [PassengerRoute] {
        guard origin != destination, station(id: origin) != nil, station(id: destination) != nil,
              limit > 0 else { return [] }
        var searches = PassengerRouteSearches(graph: shared ?? PassengerRouteGraph(world: self))
        return passengerRoutes(from: origin, to: destination, limit: limit, searches: &searches)
    }

    /// The same, on the graph of `searches`. With `choicesOnly`, only the
    /// routes cheap enough to be a choice are sure to be among them
    /// (``PassengerRouteSearches/routes(from:to:limit:choicesOnly:)``).
    func passengerRoutes(from origin: StationID, to destination: StationID, limit: Int = 3,
                         choicesOnly: Bool = false, searches: inout PassengerRouteSearches) -> [PassengerRoute] {
        guard origin != destination, station(id: origin) != nil, station(id: destination) != nil,
              limit > 0 else { return [] }
        // The search ranks by the whole minutes of the total seconds; a
        // route's cost rounds each part up (a walk, or a penalty that is
        // not whole minutes), which can put a later route first.
        return searches.routes(from: origin, to: destination, limit: min(limit, 3), choicesOnly: choicesOnly)
            .sorted(by: passengerRoutePrecedes)
    }

    /// Splits one day's OD demand among the usable route options. Choices
    /// more than five minutes or half the fastest route's cost slower than
    /// the fastest one are omitted. Remaining choices receive inverse-cost
    /// integer weights; largest remainders get the leftover passengers, in
    /// route order. This native policy replaces the reference backend's
    /// unavailable `choiceProb` planner. The result is derived from current
    /// service and is not saved.
    ///
    /// `count` is one day's OD demand, at most the largest daily station demand.
    /// An invalid count or an unreachable pair returns no allocations.
    public func passengerRouteAllocations(
        from origin: StationID, to destination: StationID, count: Int64
    ) -> [PassengerRouteAllocation] {
        guard (1...StationDemand.maximumDailyTrips).contains(count) else { return [] }
        let choices = passengerRouteChoices(from: origin, to: destination)
        let shares = Self.apportion(count, by: choices.map(\.weight))
        return zip(choices, shares).map { PassengerRouteAllocation(route: $0.0.route, count: $0.1) }
    }

    func passengerRouteChoices(from origin: StationID, to destination: StationID,
                               graph: PassengerRouteGraph? = nil) -> [PassengerRouteChoice] {
        var searches = PassengerRouteSearches(graph: graph ?? PassengerRouteGraph(world: self))
        return passengerRouteChoices(from: origin, to: destination, searches: &searches)
    }

    /// The same, keeping the searches from `origin` in `searches` for the
    /// next destination.
    func passengerRouteChoices(from origin: StationID, to destination: StationID,
                               searches: inout PassengerRouteSearches) -> [PassengerRouteChoice] {
        let routes = passengerRoutes(from: origin, to: destination, choicesOnly: true, searches: &searches)
        guard let fastest = routes.first?.totalMinutes else { return [] }
        let allowance = PassengerRouteChoice.allowance(fastest: fastest)
        return routes.filter { $0.totalMinutes - fastest <= allowance && $0.legs.count <= 32 }
            .map { PassengerRouteChoice(route: $0, weight: max(1, 10_000 / max(1, $0.totalMinutes))) }
    }

    /// Returns whether `origin` can reach `destination` in
    /// ``passengerRouteChoices(from:to:searches:)``.
    ///
    /// Uses the unbanned shortest path when it has at most 32 legs (its
    /// part-rounded `totalMinutes` exceeds the fastest choice's by at most 2 <=
    /// `allowance` 5, so it is guaranteed to survive the filter) and falls back
    /// to full choice enumeration only above 32 legs.
    func hasPassengerRouteChoice(from origin: StationID, to destination: StationID,
                                 searches: inout PassengerRouteSearches) -> Bool {
        guard origin != destination, station(id: origin) != nil, station(id: destination) != nil,
              let first = searches.route(from: origin, to: destination) else {
            return false
        }
        return (!first.legs.isEmpty && first.legs.count <= 32)
            || !passengerRouteChoices(from: origin, to: destination, searches: &searches).isEmpty
    }
}

/// The route choices already worked out, by the connected part of the
/// derived graph their origin is in. Not game state: never saved, and two
/// worlds compare equal whatever it holds.
///
/// A search from a station reads only the part of the graph it can reach:
/// its paths (in the graph's order, which breaks exact ties), the walks
/// between its stations, which of them are closed and what changing
/// between the platforms its calls stand at costs; not the paths'
/// daily capacities, and not the other parts. So the choices from an
/// origin are a pure function of its part (a ``Component``), and keeping
/// them while that part is unchanged gives exactly what working them out
/// again would, however the rest of the graph changed (decision 470: a
/// line built far away, or a train bought, worked every route out again,
/// 5–14 s in 92.1's game of 81 stations). The parts of the last
/// ``generations`` graphs are kept, so a plan at night, when no line runs,
/// does not drop the day's (派工單 BK).
struct PassengerRouteMemo: Equatable, Sendable {
    struct Pair: Hashable, Sendable {
        let origin: StationID
        let destination: StationID
    }

    /// What a search reads of a ``PassengerRouteGraph/ServicePath``.
    struct Path: Hashable, Sendable {
        let line: LineID
        let pattern: Int?
        let direction: LineDirection
        let stations: [StationID]
        let runSeconds: [Int64]
        let headway: Int64
        let isRing: Bool
        let dwellSeconds: Int64
        /// Decision 2168: which calls stand at which named platform, as the
        /// cost of a change is looked up by them (decision 912).
        let platforms: [TrackPlatform?]

        init(_ path: PassengerRouteGraph.ServicePath) {
            line = path.line
            pattern = path.pattern
            direction = path.direction
            stations = path.stations
            runSeconds = path.runSeconds
            headway = path.headway
            isRing = path.isRing
            dwellSeconds = path.dwellSeconds
            platforms = path.platforms
        }
    }

    /// A connected part of a graph, its stations joined by its paths and
    /// walks: everything a search from one of them reads.
    struct Component: Hashable, Sendable {
        let paths: [Path]
        let walks: [StationID: [PassengerWalk]]
        let closed: Set<StationID>
        /// Decision 2168: the changes between named platforms at its own
        /// stations only, so that a platform moved in another part, or a
        /// track laid there, leaves this one's choices kept.
        let platformChanges: [PassengerRouteGraph.PlatformPair: PlatformChange]
    }

    /// How many graphs back a part last used is kept.
    static let generations = 4

    private(set) var graph: PassengerRouteGraph?
    /// The parts of ``graph``, and the choices from origins in each.
    private var parts: [Component] = []
    private var choicesByPart: [[Pair: [PassengerRouteChoice]]] = []
    /// Each served station's part, by index in ``parts``.
    private var partOf: [StationID: Int] = [:]
    /// The choices from origins the graph does not serve: none, at once.
    private var unserved: [Pair: [PassengerRouteChoice]] = [:]
    /// The parts of earlier graphs, with the number of the last graph that
    /// had each.
    private var kept: [Component: (choices: [Pair: [PassengerRouteChoice]], generation: Int)] = [:]
    private var generation = 0

    static func == (_: Self, _: Self) -> Bool {
        true
    }

    /// The choices worked out between `pair`'s stations on the graph last
    /// used, if any.
    subscript(pair: Pair) -> [PassengerRouteChoice]? {
        get {
            if let part = partOf[pair.origin] { return choicesByPart[part][pair] }
            return unserved[pair]
        }
        set {
            if let part = partOf[pair.origin] {
                choicesByPart[part][pair] = newValue
            } else {
                unserved[pair] = newValue
            }
        }
    }

    /// Whether choices from `origin` are held for its part of the graph
    /// last used: then its part was worked out before.
    func hasChoices(from origin: StationID) -> Bool {
        guard let part = partOf[origin] else { return false }
        return choicesByPart[part].keys.contains { $0.origin == origin }
    }

    /// How many pairs' choices are held, for the current graph and kept.
    var count: Int {
        choicesByPart.reduce(unserved.count) { $0 + $1.count } + kept.values.reduce(0) { $0 + $1.choices.count }
    }

    /// Goes on to `graph`: keeps the choices of each of its parts that the
    /// current graph or one of the ``generations`` before had.
    mutating func use(_ graph: PassengerRouteGraph) {
        guard self.graph != graph else { return }
        stow()
        generation += 1
        self.graph = graph
        unserved = [:]
        partOf = [:]
        let found = Self.components(of: graph)
        parts = found.parts
        partOf = found.partOf
        choicesByPart = parts.map { kept.removeValue(forKey: $0)?.choices ?? [:] }
        kept = kept.filter { generation - $0.value.generation < Self.generations }
    }

    /// Takes in the choices `other` worked out: the same parts have the
    /// same choices, so it adds only the pairs this one has not.
    mutating func absorb(_ other: Self) {
        var other = other
        other.stow()
        for (part, entry) in other.kept {
            if let index = parts.firstIndex(of: part) {
                choicesByPart[index].merge(entry.choices) { mine, _ in mine }
            } else if kept[part] != nil {
                kept[part]!.choices.merge(entry.choices) { mine, _ in mine }
                kept[part]!.generation = max(kept[part]!.generation, generation)
            } else {
                kept[part] = (entry.choices, generation)
            }
        }
    }

    /// Moves the current graph's parts into ``kept``.
    private mutating func stow() {
        for (part, choices) in zip(parts, choicesByPart) {
            kept[part] = (choices, generation)
        }
        parts = []
        choicesByPart = []
    }

    /// The connected parts of `graph`, in the order of their first paths,
    /// and each served station's.
    static func components(of graph: PassengerRouteGraph) -> (parts: [Component], partOf: [StationID: Int]) {
        var parent: [StationID: StationID] = [:]
        func root(_ station: StationID) -> StationID {
            var current = station
            while let next = parent[current], next != current { current = next }
            var step = station
            while let next = parent[step], next != current {
                parent[step] = current
                step = next
            }
            return current
        }
        func join(_ a: StationID, _ b: StationID) {
            let (left, right) = (root(a), root(b))
            if left != right { parent[max(left, right)] = min(left, right) }
        }
        for path in graph.paths {
            for station in path.stations where parent[station] == nil { parent[station] = station }
            for (a, b) in zip(path.stations, path.stations.dropFirst()) { join(a, b) }
        }
        for (from, walks) in graph.walks {
            for walk in walks where parent[from] != nil && parent[walk.to] != nil { join(from, walk.to) }
        }
        var index: [StationID: Int] = [:]
        var paths: [[Path]] = []
        for path in graph.paths {
            let top = root(path.stations[0])
            if index[top] == nil {
                index[top] = paths.count
                paths.append([])
            }
            paths[index[top]!].append(Path(path))
        }
        var walks = Array(repeating: [StationID: [PassengerWalk]](), count: paths.count)
        var closed = Array(repeating: Set<StationID>(), count: paths.count)
        var partOf: [StationID: Int] = [:]
        for station in parent.keys {
            let part = index[root(station)]!
            partOf[station] = part
            if let list = graph.walks[station] { walks[part][station] = list }
            if graph.closed.contains(station) { closed[part].insert(station) }
        }
        var changes = Array(repeating: [PassengerRouteGraph.PlatformPair: PlatformChange](), count: paths.count)
        for (pair, change) in graph.platformChanges {
            // Both platforms of a pair are the station's their calls are at.
            if let part = partOf[pair.from.station] { changes[part][pair] = change }
        }
        let parts = paths.indices.map {
            Component(paths: paths[$0], walks: walks[$0], closed: closed[$0], platformChanges: changes[$0])
        }
        return (parts, partOf)
    }
}

/// Every constant of changing trains (Phase 5F), in one place so that a
/// balance change is a one-line edit. Each is ported from the owner's `Ci/`
/// reference (`Ci/reference_snapshot/lib/app__q_c234188b7c397f91.js`) or
/// the `Railway/` site, cited where it is defined.
///
/// Two different things are made from them:
///
/// - The **perceived cost** of a change in route choice: the transfer
///   penalty of its tier (``PassengerTransferTier/penaltySeconds``, 12
///   minutes for a change of line at one station) plus, for a change
///   between stations, the walk. Passengers weigh routes by it; it never
///   delays anyone.
/// - The **actual delay** before a passenger who changed may board:
///   ``minimumChangeSeconds`` or the walk, whichever is longer (none for
///   another train of the same line at the same station).
public enum PassengerTransferRules {
    /// The transfer base the tier factors multiply: 15 minutes (`换乘基准`,
    /// `r = 15` in `metroDebugCompareCentralToAirportTimings`, "the same as
    /// the flow service's default").
    public static let baseSeconds: Int64 = 900

    /// The tier factors, in tenths of ``baseSeconds``: the reference's
    /// `{overlap: .8, "same-platform": .8, passage: 1.2, virtual: 1.7}`
    /// (`metroDebugCompareCentralToAirportTimings`).
    public static let overlapFactorTenths: Int64 = 8
    public static let samePlatformFactorTenths: Int64 = 8
    public static let passageFactorTenths: Int64 = 12
    public static let virtualFactorTenths: Int64 = 17

    /// The tiers' distance limits, inclusive: `MOVE_TRANSFER_OVERLAP_MAX_M`
    /// = 20, `MOVE_TRANSFER_SAME_PLATFORM_MAX_M` = 50 and
    /// `MOVE_TRANSFER_PASSAGE_MAX_M` = 250 (`_classifyMoveTransferDistance`);
    /// farther is `virtual`.
    public static let overlapMaximumMetres: Int64 = 20
    public static let samePlatformMaximumMetres: Int64 = 50
    public static let passageMaximumMetres: Int64 = 250

    /// Stations strictly closer than this walk to each other: 450 m, the
    /// `Railway/` site's transfer rule
    /// (`Railway/taiwan-rail-reference-clean/source/data/station_transfers.json`,
    /// `criteria.maxDistanceM`, `haversine_meters < maxDistanceM`), here on
    /// the world's plane. (The `Ci/` reference links stations beyond a
    /// passage only through a transfer group the player sets up; game
    /// stations have none.)
    public static let maximumWalkMetres: Int64 = 450

    /// Walking speed between stations: 5 km/h (`metroNavigationTransfers`,
    /// `haversine / (5e3 / 3600)`; `n = 5` in
    /// `metroDebugCompareCentralToAirportTimings`, "the same as the flow
    /// service's default").
    public static let walkingMetresPerHour: Int64 = 5_000

    /// The least time between getting off one train and boarding another
    /// line's, walk included: `METRO_NAVIGATION_MIN_TRANSFER_SEC` = 120.
    /// The actual delay; never part of the perceived cost.
    public static let minimumChangeSeconds: Int64 = 120
}

/// A change of trains' transfer type by distance (Phase 5F, see
/// ``PassengerTransferRules``): `_classifyMoveTransferDistance` and the
/// classifier of `metroDebugCompareCentralToAirportTimings`. A change
/// between lines at one station is the reference's default type for one
/// station, ``samePlatform``.
public enum PassengerTransferTier: String, CaseIterable, Sendable {
    case overlap
    case samePlatform
    case passage
    case virtual

    /// The tier's transfer penalty, a perceived route-choice cost only:
    /// ``PassengerTransferRules/baseSeconds`` times the tier's factor,
    /// exactly in seconds (720, 720, 1080 and 1530 with the reference's
    /// values).
    public var penaltySeconds: Int64 {
        let tenths = switch self {
        case .overlap: PassengerTransferRules.overlapFactorTenths
        case .samePlatform: PassengerTransferRules.samePlatformFactorTenths
        case .passage: PassengerTransferRules.passageFactorTenths
        case .virtual: PassengerTransferRules.virtualFactorTenths
        }
        return PassengerTransferRules.baseSeconds * tenths / 10
    }

    /// The tier of stations `squaredDistance` world units² apart, or `nil`
    /// when they are too far apart to walk
    /// (``PassengerTransferRules/maximumWalkMetres`` or more).
    static func of(squaredDistance: Int64) -> PassengerTransferTier? {
        func within(_ metres: Int64) -> Bool {
            let units = metres * WorldCoordinate.unitsPerMetre
            return squaredDistance <= units * units
        }
        let farthest = PassengerTransferRules.maximumWalkMetres * WorldCoordinate.unitsPerMetre
        guard squaredDistance < farthest * farthest else { return nil }
        if within(PassengerTransferRules.overlapMaximumMetres) { return .overlap }
        if within(PassengerTransferRules.samePlatformMaximumMetres) { return .samePlatform }
        if within(PassengerTransferRules.passageMaximumMetres) { return .passage }
        return .virtual
    }

    /// The walk across `squaredDistance` world units² at
    /// ``PassengerTransferRules/walkingMetresPerHour``, in whole seconds
    /// rounded up (5 km/h: 0.72 s a metre, 9/800 s a world unit).
    static func walkSeconds(squaredDistance: Int64) -> Int64 {
        var units = FixedPoint.squareRoot(squaredDistance)
        if units * units < squaredDistance { units += 1 }
        let perHour = PassengerTransferRules.walkingMetresPerHour * WorldCoordinate.unitsPerMetre
        let numerator = units * GameTime.secondsPerHour
        return (numerator + perHour - 1) / perHour
    }
}

/// A walk from a station to another one nearby, to change trains there
/// (Phase 5F): how long it takes and its transfer tier. Derived from the
/// stations' points; never saved.
public struct PassengerWalk: Hashable, Sendable {
    /// The station walked to.
    public let to: StationID
    /// The walk at ``PassengerTransferRules/walkingMetresPerHour``, in
    /// whole seconds rounded up.
    public let seconds: Int64
    public let tier: PassengerTransferTier

    /// The walk from `origin` to `destination`, the point of station
    /// `station`, or `nil` if they stand ``GameWorld/walkingTransferMetres``
    /// or more apart, unless they are `linked` in a transfer group
    /// (decision 81): then any distance walks, ``PassengerTransferTier/virtual``
    /// beyond the limit. Exact on the squared distance.
    init?(from origin: PlanPoint, to destination: PlanPoint, station: StationID, linked: Bool = false) {
        let dx = origin.x - destination.x
        let dy = origin.y - destination.y
        let squared = dx * dx + dy * dy
        guard let tier = PassengerTransferTier.of(squaredDistance: squared) ?? (linked ? .virtual : nil) else { return nil }
        to = station
        seconds = PassengerTransferTier.walkSeconds(squaredDistance: squared)
        self.tier = tier
    }
}
