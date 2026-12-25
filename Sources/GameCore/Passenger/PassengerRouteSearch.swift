// The search for passenger routes on a ``PassengerRouteGraph``, and the
// second and third routes of a pair of stations found with it (decision
// 1889; before it, 派工單 AQ, BB, PLANDAY and PLANDAY-2, decision 470).

/// The legs of a search's labels, for exact ties, sharing their prefixes.
/// A label riding on changes only its last leg, so it is a new node beside
/// the old one; a label boarding keeps its node (派工單 PLANDAY).
struct PassengerRouteOrders {
    /// One leg, after those of the node `parent` (-1: the first leg),
    /// `depth` legs in all.
    struct Node {
        let line: Int
        let from: Int
        let to: Int
        let parent: Int32
        let depth: Int32
    }

    var nodes: [Node] = []

    private func depth(_ order: Int32) -> Int32 {
        order < 0 ? 0 : nodes[Int(order)].depth
    }

    /// The node of the legs of `order` (-1: none) after a ride of `line`
    /// from `board` to `to`: its last leg gone on, if already aboard.
    mutating func riding(from order: Int32, aboard: Bool, line: Int, board: Int, to: Int) -> Int32 {
        if aboard, order >= 0 {
            let last = nodes[Int(order)]
            nodes.append(Node(line: last.line, from: last.from, to: to, parent: last.parent, depth: last.depth))
        } else {
            nodes.append(Node(line: line, from: board, to: to, parent: order, depth: depth(order) + 1))
        }
        return Int32(nodes.count - 1)
    }

    /// Whether the legs of `lhs` come before those of `rhs`: the first leg
    /// that differs decides, by its line, its first and its last station;
    /// else the shorter comes first.
    func precedes(_ lhs: Int32, _ rhs: Int32) -> Bool {
        if lhs == rhs { return false }
        var left = lhs, right = rhs
        let leftDepth = depth(lhs), rightDepth = depth(rhs)
        for _ in 0..<max(0, leftDepth - rightDepth) { left = nodes[Int(left)].parent }
        for _ in 0..<max(0, rightDepth - leftDepth) { right = nodes[Int(right)].parent }
        // Up from the last position both have: the highest leg that
        // differs is the first difference.
        var first: Bool?
        while left != right {
            let a = nodes[Int(left)], b = nodes[Int(right)]
            if a.line != b.line {
                first = a.line < b.line
            } else if a.from != b.from {
                first = a.from < b.from
            } else if a.to != b.to {
                first = a.to < b.to
            }
            left = a.parent
            right = b.parent
        }
        return first ?? (leftDepth < rightDepth)
    }
}

/// Dijkstra over service calls and boarding state (``PassengerRouteMoves``),
/// from one origin with some rides banned. Each state keeps the
/// nondominated (elapsed seconds, line changes) labels, since rounding to
/// whole minutes can favor a later arrival with fewer changes. Exact metric
/// ties keep the lower full-route line/stop order.
///
/// Nothing in the search but where it stops depends on the destination: a
/// route to a station is the first label that arrives there aboard. So one
/// search answers every destination, in the order it reaches them, and is
/// resumed where it stopped for the next one; each answer is exactly the
/// one a search for that destination alone finds (派工單 AQ).
///
/// A search for one destination may be held to a bound (``restart(from:banning:toward:within:)``):
/// it makes no label from which that station is out of reach in the time.
/// It finds the same route as without, if one arrives in the time:
///
/// - a label the bound leaves out has only labels left out after it, and
///   dominates only labels left out (it takes no longer than they do, at
///   the same state);
/// - so the labels within the bound are made, kept and dropped as without
///   it, and popped in the same order: that is a strict total order of the
///   labels themselves but for its last tie-break, the order they were
///   made in, which leaving others out does not change.
struct PassengerRouteSearch {
    private struct Label {
        let total: Int64
        let changes: Int32
        let state: Int32
        /// Its legs for exact ties: a node of ``orders``, -1 for none.
        let order: Int32
        let previous: Int32
        /// The move that made it, -1 for a journey's first boarding.
        let move: Int32
    }

    /// What the heap ranks a label by, beside its number.
    private struct Open {
        /// `total` in whole minutes, rounded up.
        let minutes: Int64
        let total: Int64
        let changes: Int32
        let order: Int32
        let state: Int32
        let label: Int32

        /// Whether it is popped before `other`: a strict total order.
        func precedes(_ other: Open, orders: PassengerRouteOrders) -> Bool {
            if minutes != other.minutes { return minutes < other.minutes }
            if changes != other.changes { return changes < other.changes }
            if total != other.total { return total < other.total }
            if order != other.order {
                if orders.precedes(order, other.order) { return true }
                if orders.precedes(other.order, order) { return false }
            }
            // By path, stop, and waiting before aboard.
            if state != other.state { return state < other.state }
            return label < other.label
        }
    }

    private let moves: PassengerRouteMoves
    /// The calls whose ride to the next call is banned, by number.
    private var banned: [Int] = []
    private var labels: [Label] = []
    private var orders = PassengerRouteOrders()
    /// Each state's labels no other label dominates: a list through the
    /// labels, from `frontierHead` of the state on by `frontierNext` of each
    /// label (-1 ends it), in no order that matters (派工單 PLANDAY-2).
    private var frontierHead: [Int32]
    private var frontierNext: [Int32] = []
    private var active: [Bool] = []
    /// The states with a list, to empty them for the next search.
    private var touched: [Int32] = []
    /// A binary heap of open labels under one strict total order, so it
    /// pops exactly the label a full sort would put first.
    private var open: [Open] = []
    /// The first label to arrive at each station aboard, by station slot;
    /// -1 before one has.
    private var arrived: [Int32]
    /// The least seconds from each state to the station searched for; empty
    /// for a search with no bound.
    private var toward: [Int64] = []
    private var bound = Int64.max
    /// The least seconds of a route by a label the bound left out, by
    /// `toward`; `nil` when it left none out.
    private(set) var beyondBound: Int64?

    /// How many labels it has made.
    var size: Int { labels.count }

    init(_ moves: PassengerRouteMoves) {
        self.moves = moves
        frontierHead = Array(repeating: -1, count: moves.states)
        arrived = Array(repeating: -1, count: moves.callsAt.count)
    }

    /// Starts afresh from station slot `origin`, with the rides from the
    /// calls `banned` banned. With `toward` (``PassengerRouteMoves/secondsToward(slot:)``
    /// of one station, on the graph with no ride banned), only routes that
    /// arrive there within `bound` seconds are looked for.
    mutating func restart(from origin: Int, banning banned: [Int], toward: [Int64] = [], within bound: Int64 = .max) {
        for state in touched { frontierHead[Int(state)] = -1 }
        touched.removeAll(keepingCapacity: true)
        for slot in arrived.indices { arrived[slot] = -1 }
        labels.removeAll(keepingCapacity: true)
        orders.nodes.removeAll(keepingCapacity: true)
        frontierNext.removeAll(keepingCapacity: true)
        active.removeAll(keepingCapacity: true)
        open.removeAll(keepingCapacity: true)
        self.banned = banned
        self.toward = toward
        self.bound = bound
        beyondBound = nil
        guard !moves.closed[origin] else { return }
        for call in moves.callsAt[origin] {
            offer(total: moves.wait[Int(call)], changes: 0, state: 2 * call, order: -1, previous: -1, move: -1)
        }
    }

    /// The way that arrives first at station slot `target`, searching on
    /// from where the last question stopped if it has not been reached yet.
    /// With `resuming` false the search stops at once when it arrives and
    /// cannot be asked again.
    mutating func way(to target: Int, resuming: Bool = true) -> PassengerRouteMoves.Way? {
        guard !moves.closed[target] else { return nil }
        while arrived[target] < 0 {
            guard let index = popFirst() else { return nil }
            guard active[Int(index)] else { continue }
            let state = labels[Int(index)].state
            // Only a ride arrives: a walk ends where another ride starts.
            if state & 1 == 1 {
                let slot = Int(moves.slot[Int(state / 2)])
                if arrived[slot] < 0 { arrived[slot] = index }
                if slot == target && !resuming { break }
            }
            // A search for this destination alone would stop here, after
            // arriving; another goes on from this label.
            expand(index)
        }
        var taken: [Int32] = []
        var label = labels[Int(arrived[target])]
        while label.previous >= 0 {
            taken.append(label.move)
            label = labels[Int(label.previous)]
        }
        return PassengerRouteMoves.Way(boarding: Int(label.state / 2), taken: taken.reversed())
    }

    private mutating func push(_ label: Open) {
        open.append(label)
        var child = open.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard label.precedes(open[parent], orders: orders) else { break }
            open[child] = open[parent]
            child = parent
        }
        open[child] = label
    }

    private mutating func popFirst() -> Int32? {
        guard let first = open.first else { return nil }
        let last = open.removeLast()
        guard !open.isEmpty else { return first.label }
        var parent = 0
        while true {
            let left = 2 * parent + 1
            guard left < open.count else { break }
            var best = left
            if left + 1 < open.count, open[left + 1].precedes(open[left], orders: orders) { best = left + 1 }
            guard open[best].precedes(last, orders: orders) else { break }
            open[parent] = open[best]
            parent = best
        }
        open[parent] = last
        return first.label
    }

    /// Keeps the label unless the bound leaves it out or a label at its
    /// state dominates it (it takes no longer, with no more changes, and
    /// comes no later in the order of legs where both are the same);
    /// whether it kept it.
    @discardableResult
    private mutating func offer(total: Int64, changes: Int32, state: Int32, order: Int32, previous: Int32, move: Int32) -> Bool {
        if !toward.isEmpty {
            let least = total + toward[Int(state)]
            if least > bound {
                beyondBound = min(beyondBound ?? .max, least)
                return false
            }
        }
        let head = frontierHead[Int(state)]
        var cursor = head
        while cursor >= 0 {
            let other = labels[Int(cursor)]
            if other.total <= total, other.changes <= changes,
               other.total < total || other.changes < changes || !orders.precedes(order, other.order) {
                return false
            }
            cursor = frontierNext[Int(cursor)]
        }
        // Those it dominates leave the list.
        var previousInList: Int32 = -1
        cursor = head
        while cursor >= 0 {
            let next = frontierNext[Int(cursor)]
            let other = labels[Int(cursor)]
            if total <= other.total, changes <= other.changes,
               total < other.total || changes < other.changes || !orders.precedes(other.order, order) {
                active[Int(cursor)] = false
                if previousInList < 0 { frontierHead[Int(state)] = next } else { frontierNext[Int(previousInList)] = next }
            } else {
                previousInList = cursor
            }
            cursor = next
        }
        if head < 0 { touched.append(state) }
        let index = Int32(labels.count)
        labels.append(Label(total: total, changes: changes, state: state, order: order, previous: previous, move: move))
        active.append(true)
        frontierNext.append(frontierHead[Int(state)])
        frontierHead[Int(state)] = index
        push(Open(minutes: passengerMinutesRoundingUp(total, by: GameTime.secondsPerMinute), total: total,
                  changes: changes, order: order, state: state, label: index))
        return true
    }

    /// Offers every label one move on from label `index`.
    private mutating func expand(_ index: Int32) {
        let label = labels[Int(index)]
        let call = Int(label.state / 2)
        for move in Int(moves.first[Int(label.state)])..<Int(moves.first[Int(label.state) + 1]) {
            let to = moves.to[move]
            guard to & 1 == 1 else {
                offer(total: label.total + moves.seconds[move], changes: label.changes + moves.changes[move], state: to,
                      order: label.order, previous: index, move: Int32(move))
                continue
            }
            if banned.contains(call) { continue }
            let next = orders.riding(from: label.order, aboard: label.state & 1 == 1, line: moves.line[call],
                                     board: moves.station[call], to: moves.station[call + 1])
            if !offer(total: label.total + moves.seconds[move], changes: label.changes, state: to,
                      order: next, previous: index, move: Int32(move)) {
                // No label holds the node.
                orders.nodes.removeLast()
            }
        }
    }
}

/// The searches of one plan on one graph, and what they learn of it that
/// the next pair of stations reads too: the search from the origin last
/// asked with no ride banned (a plan asks its pairs origin by origin), and
/// the least seconds toward each destination.
///
/// Decision 1889: the second and third routes of a pair come from searches
/// with rides of the routes before them banned (``routes(from:to:limit:choicesOnly:)``).
/// Up to then each such search ran on until it arrived, over the whole
/// network where the ban left no way or a long one, and was kept for the
/// next destinations: with all of Kansai's sixteen lines joined into one
/// network that was over a thousand seconds at the first plan. Now each
/// search is for one pair, held to the time a route that matters can take,
/// and a ban that cannot give one is not searched at all.
struct PassengerRouteSearches {
    let graph: PassengerRouteGraph
    private let moves: PassengerRouteMoves
    private var origin: Int?
    private var unbanned: PassengerRouteSearch
    private var bounded: PassengerRouteSearch
    /// From ``origin``, with no ride banned; worked out when asked.
    private var reach: PassengerRouteMoves.Reach?
    /// Each destination's ``PassengerRouteMoves/secondsToward(slot:)``, by
    /// station slot; worked out when asked.
    private var toward: [[Int64]]
    /// Each call's place in the route whose rides are banned, or -1.
    private var place: [Int32]
    /// Each state's part (``bounds(on:to:banning:reach:within:)``).
    private var part: [Int32]
    /// How many searches held to a bound have been made, and the labels
    /// they made (for the tests: the work, counted, not timed).
    private(set) var boundedSearches = 0
    private(set) var boundedLabels = 0

    init(graph: PassengerRouteGraph) {
        self.graph = graph
        moves = PassengerRouteMoves(graph)
        unbanned = PassengerRouteSearch(moves)
        bounded = PassengerRouteSearch(moves)
        toward = Array(repeating: [], count: moves.callsAt.count)
        place = Array(repeating: -1, count: moves.calls)
        part = Array(repeating: 0, count: moves.states)
    }

    /// The cheapest way from `origin` to `destination`, both by station slot.
    private mutating func first(from origin: Int, to destination: Int) -> PassengerRouteMoves.Way? {
        if origin != self.origin {
            self.origin = origin
            unbanned.restart(from: origin, banning: [])
            reach = nil
        }
        return unbanned.way(to: destination)
    }

    /// The cheapest route from `origin` to `destination`.
    mutating func route(from origin: StationID, to destination: StationID) -> PassengerRoute? {
        guard let from = graph.lookup.slot[origin], let to = graph.lookup.slot[destination] else { return nil }
        return first(from: from, to: to).map(moves.route(of:))
    }

    private struct Found {
        let route: PassengerRoute
        let way: PassengerRouteMoves.Way
        /// The rides banned to find it, by the calls they leave.
        let bans: [Int]
        /// Which of the rides of the route before it was banned last.
        let place: Int
    }

    /// Up to `limit` (at most 3) distinct routes from `origin` to
    /// `destination`: the cheapest; the first of those found with one of its
    /// rides banned; and the first of the rest of those and the ones found
    /// with one of the second's rides banned as well (by
    /// ``passengerRoutePrecedes(_:_:)``).
    ///
    /// With `choicesOnly`, a route that costs more than a choice may
    /// (``PassengerRouteChoice/allowance(fastest:)``) can be left out, or
    /// another such route given in its place; all that cost no more are the
    /// same.
    ///
    /// Not every ban is searched:
    ///
    /// - Of the routes the bans of one route find, only the first is taken
    ///   now, and when a third is still to come the second of them after it.
    ///   ``bounds(on:to:banning:reach:within:)`` gives the least time a
    ///   route avoiding each ride takes, so once enough routes are found, a
    ///   ride whose bound is above the last of them that matters needs no
    ///   search: whatever it finds costs more.
    /// - Rides one after another that every route in the time takes all or
    ///   none of (``gaps(on:count:reach:to:)``) find the same route: one
    ///   search answers for them all.
    /// - A limit below 1 asks for none (decision 2183).
    mutating func routes(from origin: StationID, to destination: StationID, limit: Int, choicesOnly: Bool) -> [PassengerRoute] {
        guard limit > 0, let from = graph.lookup.slot[origin], let to = graph.lookup.slot[destination],
              let cheapest = first(from: from, to: to) else { return [] }
        var chosen = Found(route: moves.route(of: cheapest), way: cheapest, bans: [], place: 0)
        var selected = [chosen.route]
        guard limit > 1 else { return selected }
        if toward[to].isEmpty { toward[to] = moves.secondsToward(slot: to) }
        if reach == nil { reach = moves.reach(fromSlot: from) }
        // A route's parts are each rounded up to whole minutes, so it costs
        // at most two minutes more than its seconds together. Past the
        // allowance by that, a route is no choice, nor is any found by
        // banning one of its rides too.
        let fastest = chosen.route.totalMinutes
        let ceiling = choicesOnly ? fastest + PassengerRouteChoice.allowance(fastest: fastest) + 2 : Int64.max
        var candidates: [Found] = []
        var known = reach!
        while true {
            // The routes still to take: this one, and any after it.
            let needed = limit - selected.count
            var most = Self.last(needed, of: candidates, ceiling: ceiling)
            let ban = chosen.bans.last
            if let ban {
                known = moves.reach(known, banning: ban, after: Int32(chosen.place), parts: part, toward: toward[to],
                                    within: Self.seconds(most))
            }
            let rides = moves.rides(of: chosen.way)
            let bounds = bounds(on: rides, to: to, banning: ban, reach: known, within: Self.seconds(most))
            let gaps = gaps(on: chosen.way, count: rides.count, reach: known, to: to)
            var answered = [Bool](repeating: false, count: rides.count)
            var found: [Found] = []
            for place in rides.indices.sorted(by: { (bounds[$0], $0) < (bounds[$1], $1) }) where !answered[place] {
                guard bounds[place] < PassengerRouteMoves.unreachable, Self.minutes(bounds[place]) <= most else { break }
                let (way, minutes) = way(from: from, to: to, banning: chosen.bans + [rides[place]], least: bounds[place], within: most)
                // The rides beside it that this search answers for.
                var first = place, last = place
                while first > 0, gaps[first - 1] > Self.seconds(minutes) { first -= 1 }
                while last + 1 < rides.count, gaps[last] > Self.seconds(minutes) { last += 1 }
                for same in first...last { answered[same] = true }
                guard let way else { continue }
                let route = moves.route(of: way)
                guard !selected.contains(route), !candidates.contains(where: { $0.route == route }) else { continue }
                // Found by several bans, it is the first one's.
                let this = Found(route: route, way: way, bans: chosen.bans + [rides[first]], place: first)
                if let same = found.firstIndex(where: { $0.route == route }) {
                    if first < found[same].place { found[same] = this }
                    continue
                }
                found.append(this)
                most = Self.last(needed, of: candidates + found, ceiling: ceiling)
            }
            candidates += found.sorted { $0.place < $1.place }
            guard !candidates.isEmpty else { break }
            candidates.sort { passengerRoutePrecedes($0.route, $1.route) }
            chosen = candidates.removeFirst()
            selected.append(chosen.route)
            if selected.count == limit { break }
        }
        return selected
    }

    /// The most minutes a route may take to be among the first `count` of
    /// `candidates` and itself, at most `ceiling`.
    private static func last(_ count: Int, of candidates: [Found], ceiling: Int64) -> Int64 {
        guard candidates.count >= count else { return ceiling }
        if count == 1 { return min(ceiling, candidates.lazy.map(\.route.totalMinutes).min()!) }
        return min(ceiling, candidates.map(\.route.totalMinutes).sorted()[count - 1])
    }

    private static func minutes(_ seconds: Int64) -> Int64 { passengerMinutesRoundingUp(seconds, by: GameTime.secondsPerMinute) }

    private static func seconds(_ minutes: Int64) -> Int64 {
        minutes < PassengerRouteMoves.unreachable / GameTime.secondsPerMinute ? minutes * GameTime.secondsPerMinute : PassengerRouteMoves.unreachable - 1
    }

    /// The cheapest way from station slot `origin` to `target` with the
    /// rides from `bans` banned, if it takes no more than `most` minutes,
    /// and the minutes the search that answered was held to. It takes at
    /// least `least` seconds: the search is held to that many minutes first,
    /// and to the least a label it left out may take next.
    private mutating func way(from origin: Int, to target: Int, banning bans: [Int], least: Int64,
                              within most: Int64) -> (way: PassengerRouteMoves.Way?, minutes: Int64) {
        var minutes = Self.minutes(least)
        while minutes <= most {
            boundedSearches += 1
            bounded.restart(from: origin, banning: bans, toward: toward[target], within: Self.seconds(minutes))
            let way = bounded.way(to: target, resuming: false)
            boundedLabels += bounded.size
            if let way { return (way, minutes) }
            guard let beyond = bounded.beyondBound, beyond < PassengerRouteMoves.unreachable else { break }
            minutes = Self.minutes(beyond)
        }
        return (nil, most)
    }

    /// The least seconds a route to station slot `target` avoiding each of
    /// `rides` (the calls the rides of one route leave, in its order) takes,
    /// if at most `limit`; ``PassengerRouteMoves/unreachable`` otherwise.
    /// `reach` is from the origin with `ban` banned.
    ///
    /// Every state is given a part: how many of `rides` the way `reach`
    /// takes there has behind it (as many as there are, at the target). A
    /// route avoiding ride `i` begins in a part up to `i` and ends in a
    /// later one, so it makes some move from one to the other that is not
    /// that ride; and a route making a move takes at least the seconds to
    /// where it starts, its own, and those from where it ends to the target.
    /// This holds whatever the parts are; these make the bound the true
    /// least seconds nearly always.
    private mutating func bounds(on rides: [Int], to target: Int, banning ban: Int?, reach: PassengerRouteMoves.Reach,
                                 within limit: Int64) -> [Int64] {
        var bounds = [Int64](repeating: PassengerRouteMoves.unreachable, count: rides.count)
        for (index, call) in rides.enumerated() { place[call] = Int32(index) }
        let toward = toward[target]
        for state in reach.order {
            let state = Int(state)
            guard reach.seconds[state] + toward[state] <= limit else { continue }
            if state & 1 == 1, Int(moves.slot[state / 2]) == target {
                part[state] = Int32(rides.count)
                continue
            }
            let before = Int(reach.before[state])
            guard before >= 0 else {
                part[state] = 0
                continue
            }
            // Only the ride from the call before leads to a state aboard.
            part[state] = state & 1 == 1 && place[before / 2] >= 0 ? max(part[before], place[before / 2] + 1) : part[before]
        }
        for state in reach.order {
            let state = Int(state), seconds = reach.seconds[state]
            guard seconds + toward[state] <= limit else { continue }
            let from = part[state]
            guard from < rides.count else { continue }
            for move in Int(moves.first[state])..<Int(moves.first[state + 1]) {
                let next = Int(moves.to[move]), total = seconds + moves.seconds[move] + toward[next]
                guard total <= limit, part[next] > from else { continue }
                var own = -1
                if next & 1 == 1 {
                    if state / 2 == ban { continue }
                    own = Int(place[state / 2])
                }
                for index in Int(from)..<Int(part[next]) where index != own && total < bounds[index] {
                    bounds[index] = total
                }
            }
        }
        for call in rides { place[call] = -1 }
        return bounds
    }

    /// Between each two rides of `way` one after the other, the least
    /// seconds a route to station slot `target` takes that has one of them
    /// and not the other; `count` is how many rides it has.
    ///
    /// A route with the first and not the second leaves the way somewhere
    /// between them; one with the second and not the first joins it there,
    /// or takes the second's train from the other side of its doors. So
    /// within fewer seconds than that, every route has both or neither, and
    /// banning either bans the same routes. The searches banning one and
    /// the other then find the same: a label only one of them makes arrives
    /// nowhere in the time, so neither does any it dominates.
    private func gaps(on way: PassengerRouteMoves.Way, count: Int, reach: PassengerRouteMoves.Reach, to target: Int) -> [Int64] {
        let toward = toward[target]
        var gaps: [Int64] = []
        gaps.reserveCapacity(count)
        // The least so far since the last ride; not before the first.
        var least = PassengerRouteMoves.unreachable
        var ridden = false
        var state = 2 * way.boarding
        for move in way.taken {
            let move = Int(move), next = Int(moves.to[move])
            if ridden {
                // Leaving the way here.
                for other in Int(moves.first[state])..<Int(moves.first[state + 1]) where other != move {
                    least = min(least, reach.seconds[state] + moves.seconds[other] + toward[Int(moves.to[other])])
                }
            }
            if next & 1 == 1 {
                if ridden {
                    // The ride taken aboard, not boarded here; or boarded.
                    let across = state ^ 1
                    let ride = Int(moves.first[across])
                    least = min(least, reach.seconds[across] + moves.seconds[ride] + toward[next])
                    gaps.append(least)
                }
                ridden = true
                least = PassengerRouteMoves.unreachable
            } else if ridden {
                // Joining the way there.
                if reach.before[next] < 0 { least = min(least, reach.seconds[next] + toward[next]) }
                for index in Int(moves.firstInto[next])..<Int(moves.firstInto[next + 1]) where Int(moves.into[index]) != move {
                    let other = Int(moves.into[index])
                    least = min(least, reach.seconds[Int(moves.from[other])] + moves.seconds[other] + toward[next])
                }
            }
            state = next
        }
        return gaps
    }
}
