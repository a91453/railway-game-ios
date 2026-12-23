// What a passenger can do next on a route graph, in flat arrays, and the
// least seconds between its places (decision 1889). The search for routes
// (``PassengerRouteSearch``) and the bounds that keep it near the routes
// it is after (``PassengerRouteSearches``) read the same moves, so a bound
// is never above what the search would find.

/// Every move on a ``PassengerRouteGraph``. A passenger is at a call,
/// waiting for its train or aboard it: a state is the call's number (its
/// path's first call's plus its stop, in the paths' order), twice, plus one
/// aboard. The moves from a state are in the order a search offers them.
final class PassengerRouteMoves: Sendable {
    /// One move's parts; its seconds are the ride's, the wait's, the
    /// change's penalty and the walk's together.
    struct Parts {
        let wait: Int64
        let transfer: Int64
        let walk: Int64
    }

    /// A way through the graph: the call it boards at first, and its moves.
    struct Way {
        let boarding: Int
        let taken: [Int32]
    }

    let paths: [PassengerRouteGraph.ServicePath]
    let calls: Int
    /// The moves from state `s` are `first[s]..<first[s + 1]`.
    let first: [Int32]
    let to: [Int32]
    let seconds: [Int64]
    let changes: [Int32]
    let parts: [Parts]
    /// The same moves by the state they lead to: those into state `s` are
    /// `into[firstInto[s]..<firstInto[s + 1]]`.
    let firstInto: [Int32]
    let into: [Int32]
    /// The state each move leaves.
    let from: [Int32]
    /// Each call's path, station slot (``PassengerRouteGraph/Lookup``) and
    /// the wait for its train.
    let path: [Int32]
    let firstCall: [Int]
    let slot: [Int32]
    let wait: [Int64]
    /// The line and the station of each call, as ``PassengerRouteOrders``
    /// compares them.
    let line: [Int]
    let station: [Int]
    /// The calls at each station slot, and the slots where nobody boards
    /// or alights.
    let callsAt: [[Int32]]
    let closed: [Bool]

    var states: Int { 2 * calls }

    init(_ graph: PassengerRouteGraph) {
        let lookup = graph.lookup
        paths = graph.paths
        calls = lookup.nodeSlot.count
        slot = lookup.nodeSlot.map(Int32.init)
        firstCall = lookup.firstNode
        closed = lookup.closed
        callsAt = lookup.calls.map { $0.map { Int32(lookup.firstNode[$0.line] + $0.stop) } }
        var path: [Int32] = [], line: [Int] = [], station: [Int] = [], wait: [Int64] = []
        for (index, service) in graph.paths.enumerated() {
            let waits = max(1, passengerMinutesRoundingUp(service.headway, by: 2)) * GameTime.secondsPerMinute
            for stop in service.stations {
                path.append(Int32(index))
                line.append(service.line.rawValue)
                station.append(stop.rawValue)
                wait.append(waits)
            }
        }
        self.path = path
        self.line = line
        self.station = station
        self.wait = wait

        var first: [Int32] = [0], to: [Int32] = [], from: [Int32] = [], seconds: [Int64] = [], changes: [Int32] = [], parts: [Parts] = []
        func add(_ state: Int, to call: Int32, aboard: Bool = false, ride: Int64 = 0, transfer: Int64 = 0, walk: Int64 = 0, changes changed: Int32) {
            let waits = aboard ? 0 : wait[Int(call)]
            from.append(Int32(state))
            to.append(2 * call + (aboard ? 1 : 0))
            seconds.append(ride + waits + transfer + walk)
            changes.append(changed)
            parts.append(Parts(wait: waits, transfer: transfer, walk: walk))
        }
        for call in 0..<calls {
            let service = graph.paths[Int(path[call])]
            let stop = call - lookup.firstNode[Int(path[call])]
            let at = lookup.nodeSlot[call]
            for aboard in [false, true] {
                let state = 2 * call + (aboard ? 1 : 0)
                if stop + 1 < service.stations.count {
                    // A passenger already aboard stays through this stop's
                    // dwell. One boarding here has waited for departure
                    // already.
                    add(state, to: Int32(call + 1), aboard: true, ride: service.runSeconds[stop] + (aboard ? service.dwellSeconds : 0), changes: 0)
                }
                // Nobody gets off, changes or walks at a closed station:
                // trains run through it (the reference's
                // `metroStationAllowsTrainServiceAtStation`,
                // `metroStationAllowsTransfer`).
                if !lookup.closed[at] {
                    if service.isRing && stop == service.stations.count - 1 {
                        // The final call is the starting station, but it
                        // ends this train's lap. Crossing to the next lap
                        // requires a new wait.
                        add(state, to: Int32(call - stop), changes: 0)
                    }
                    for other in callsAt[at] where path[Int(other)] != path[call] {
                        let sameLine = line[Int(other)] == line[call]
                        // A change of line within a station: the
                        // reference's default transfer type for one
                        // station, same-platform, unless both lines name
                        // the platforms the passenger gets off and on at
                        // (decision 912).
                        let transfer: Int64
                        if sameLine {
                            transfer = 0
                        } else if aboard, let a = lookup.platform[call], let b = lookup.platform[Int(other)],
                                  let change = lookup.changes[PassengerRouteGraph.PlatformPair(from: a, to: b)] {
                            transfer = change.penaltySeconds
                        } else {
                            transfer = PassengerTransferTier.samePlatform.penaltySeconds
                        }
                        add(state, to: other, transfer: transfer, changes: sameLine ? 0 : 1)
                    }
                    // A passenger who has just got off may walk to a
                    // station near by and wait there for another ride:
                    // never at the start of a journey, nor twice in a row.
                    // The walk costs its time and its tier's transfer
                    // penalty (the reference's transfer link, `isXfer`).
                    if aboard {
                        for walk in lookup.walks[at] {
                            for other in callsAt[walk.slot] {
                                add(state, to: other, transfer: walk.penalty, walk: walk.seconds, changes: 1)
                            }
                        }
                    }
                }
                first.append(Int32(to.count))
            }
        }
        self.first = first
        self.to = to
        self.from = from
        self.seconds = seconds
        self.changes = changes
        self.parts = parts

        var firstInto = [Int32](repeating: 0, count: 2 * calls + 1)
        for state in to { firstInto[Int(state) + 1] += 1 }
        for state in 0..<(2 * calls) { firstInto[state + 1] += firstInto[state] }
        var next = firstInto
        var into = [Int32](repeating: 0, count: to.count)
        for (move, state) in to.enumerated() {
            into[Int(next[Int(state)])] = Int32(move)
            next[Int(state)] += 1
        }
        self.firstInto = firstInto
        self.into = into
    }

    /// The stop of call `call` on its path.
    func stop(of call: Int) -> Int { call - firstCall[Int(path[call])] }

    /// The calls the rides of a way leave.
    func rides(of way: Way) -> [Int] {
        way.taken.compactMap { to[Int($0)] & 1 == 1 ? Int(from[Int($0)] / 2) : nil }
    }

    /// The route of a way.
    func route(of way: Way) -> PassengerRoute {
        var legs: [PassengerRouteLeg] = []
        var ride: Int64 = 0, waited = wait[way.boarding], transfer: Int64 = 0, walk: Int64 = 0
        var newBoarding = true
        for move in way.taken {
            let move = Int(move)
            guard to[move] & 1 == 1 else {
                waited += parts[move].wait
                transfer += parts[move].transfer
                walk += parts[move].walk
                newBoarding = true
                continue
            }
            let call = Int(from[move] / 2), service = paths[Int(path[call])], stop = stop(of: call)
            ride += seconds[move]
            if !newBoarding, let last = legs.last, last.line == service.line && last.pattern == service.pattern &&
                last.direction == service.direction && last.to == service.stations[stop] {
                legs[legs.count - 1] = PassengerRouteLeg(line: service.line, pattern: service.pattern, direction: service.direction,
                                                          from: last.from, to: service.stations[stop + 1], rideSeconds: last.rideSeconds + seconds[move])
            } else {
                legs.append(PassengerRouteLeg(line: service.line, pattern: service.pattern, direction: service.direction,
                                              from: service.stations[stop], to: service.stations[stop + 1], rideSeconds: seconds[move]))
            }
            newBoarding = false
        }
        return PassengerRoute(legs: legs, rideMinutes: passengerMinutesRoundingUp(ride, by: GameTime.secondsPerMinute),
                              waitMinutes: waited / GameTime.secondsPerMinute, transferSeconds: transfer, walkSeconds: walk)
    }
}

/// States by their seconds, least first; equal ones by state.
struct PassengerRouteQueue {
    private var heap: [(seconds: Int64, state: Int32)] = []

    var isEmpty: Bool { heap.isEmpty }

    private static func precedes(_ a: (seconds: Int64, state: Int32), _ b: (seconds: Int64, state: Int32)) -> Bool {
        a.seconds != b.seconds ? a.seconds < b.seconds : a.state < b.state
    }

    mutating func push(_ seconds: Int64, _ state: Int32) {
        heap.append((seconds, state))
        var child = heap.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard Self.precedes(heap[child], heap[parent]) else { break }
            heap.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> (seconds: Int64, state: Int32)? {
        guard let first = heap.first else { return nil }
        let last = heap.removeLast()
        if !heap.isEmpty {
            heap[0] = last
            var parent = 0
            while true {
                let left = 2 * parent + 1
                guard left < heap.count else { break }
                var best = left
                if left + 1 < heap.count, Self.precedes(heap[left + 1], heap[left]) { best = left + 1 }
                guard Self.precedes(heap[best], heap[parent]) else { break }
                heap.swapAt(best, parent)
                parent = best
            }
        }
        return first
    }
}

extension PassengerRouteMoves {
    /// No way there.
    static let unreachable = Int64.max / 4

    /// The least seconds from each state to a train's arrival at station
    /// `slot`, aboard; ``unreachable`` where there is no way.
    func secondsToward(slot target: Int) -> [Int64] {
        var seconds = [Int64](repeating: Self.unreachable, count: states)
        var queue = PassengerRouteQueue()
        for call in callsAt[target] {
            seconds[2 * Int(call) + 1] = 0
            queue.push(0, 2 * call + 1)
        }
        while let (least, state) = queue.pop() {
            guard least == seconds[Int(state)] else { continue }
            for index in Int(firstInto[Int(state)])..<Int(firstInto[Int(state) + 1]) {
                let move = Int(into[index]), before = Int(from[move])
                let total = least + self.seconds[move]
                if total < seconds[before] {
                    seconds[before] = total
                    queue.push(total, Int32(before))
                }
            }
        }
        return seconds
    }

    /// The least seconds to each state of a journey from a station, the
    /// state before each on such a way (-1 for its first), and the states
    /// reached, each after the one before it.
    struct Reach {
        var seconds: [Int64]
        var before: [Int32]
        var order: [Int32]
    }

    func reach(fromSlot origin: Int) -> Reach {
        var reach = Reach(seconds: Array(repeating: Self.unreachable, count: states), before: Array(repeating: -1, count: states), order: [])
        guard !closed[origin] else { return reach }
        var queue = PassengerRouteQueue()
        for call in callsAt[origin] {
            reach.seconds[2 * Int(call)] = wait[Int(call)]
            queue.push(wait[Int(call)], 2 * call)
        }
        while let (least, state) = queue.pop() {
            guard least == reach.seconds[Int(state)] else { continue }
            // A state is queued again only for fewer seconds.
            reach.order.append(state)
            for move in Int(first[Int(state)])..<Int(first[Int(state) + 1]) {
                let next = Int(to[move]), total = least + seconds[move]
                if total < reach.seconds[next] {
                    reach.seconds[next] = total
                    reach.before[next] = state
                    queue.push(total, to[move])
                }
            }
        }
        return reach
    }
}

extension PassengerRouteMoves {
    /// `reach` with the ride from call `ban` banned as well, for the states
    /// on a way of at most `limit` seconds to the station `toward` is of.
    /// `parts` say of each state on such a way how many of the rides of one
    /// route the way `reach` takes there has behind it, at most
    /// (``PassengerRouteSearches``), and `ban` is the ride after `place` of
    /// them: only a way to a state in a later part can have it behind it,
    /// so only those are worked out again.
    func reach(_ reach: Reach, banning ban: Int, after place: Int32, parts: [Int32], toward: [Int64], within limit: Int64) -> Reach {
        var next = reach
        next.order.removeAll(keepingCapacity: true)
        var again: [Int32] = []
        for state in reach.order where reach.seconds[Int(state)] + toward[Int(state)] <= limit {
            if parts[Int(state)] <= place {
                next.order.append(state)
            } else {
                next.seconds[Int(state)] = Self.unreachable
                again.append(state)
            }
        }
        var queue = PassengerRouteQueue()
        for state in again {
            let state = Int(state)
            for index in Int(firstInto[state])..<Int(firstInto[state + 1]) {
                let move = Int(into[index]), before = Int(from[move])
                let total = reach.seconds[before] + seconds[move]
                guard total + toward[state] <= limit, total < next.seconds[state], parts[before] <= place,
                      state & 1 == 0 || before / 2 != ban else { continue }
                next.seconds[state] = total
                next.before[state] = Int32(before)
            }
            if next.seconds[state] < Self.unreachable { queue.push(next.seconds[state], Int32(state)) }
        }
        while let (least, state) = queue.pop() {
            guard least == next.seconds[Int(state)] else { continue }
            next.order.append(state)
            for move in Int(first[Int(state)])..<Int(first[Int(state) + 1]) {
                let after = Int(to[move]), total = least + seconds[move]
                guard total < next.seconds[after], total + toward[after] <= limit, after & 1 == 0 || Int(state / 2) != ban else { continue }
                next.seconds[after] = total
                next.before[after] = state
                queue.push(total, to[move])
            }
        }
        return next
    }
}
