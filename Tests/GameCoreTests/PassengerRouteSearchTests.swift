@testable import GameCore
import XCTest

/// The routes a passenger plan asks of ``PassengerRouteSearches`` are the
/// ones a plain search finds (``PlainPassengerRoutes``), whatever order the
/// pairs of stations are asked in, and the work for them stays in
/// proportion to the network (派工單 AQ, BB, PLANDAY, PLANDAY-2; decision
/// 1889).
final class PassengerRouteSearchTests: XCTestCase {
    /// A random network of `stations` stations: lines both ways, some rings,
    /// walks between stations near each other, a closed station or two.
    /// With `ties`, the seconds come from a few round values, some rides
    /// take none and the headways match, so that many routes cost the
    /// same and the tie-breaks decide.
    private func graph(_ random: inout SplitMix64, stations: Int, ties: Bool = false) -> PassengerRouteGraph {
        let ids = (1...stations).map { StationID(rawValue: $0) }
        var paths: [PassengerRouteGraph.ServicePath] = []
        for line in 1...(3 + random.below(4)) {
            let calls = ids.filter { _ in random.below(3) == 0 }.shuffled(using: &random)
            guard calls.count >= 2 else { continue }
            func run() -> Int64 { ties ? Int64(60 * random.below(3)) : Int64(60 + random.below(400)) }
            let runs = (1..<calls.count).map { _ in run() }
            let headway = ties ? Int64(120 * (1 + random.below(2))) : Int64(120 + random.below(1_200))
            let dwell = ties ? Int64(30 * random.below(2)) : Int64(random.below(60))
            let isRing = random.below(4) == 0
            let stops = isRing ? calls + [calls[0]] : calls
            let ringRuns = isRing ? runs + [run()] : runs
            paths.append(PassengerRouteGraph.ServicePath(
                line: LineID(rawValue: line), pattern: nil, direction: .outbound,
                stations: stops, runSeconds: ringRuns, headway: headway, isRing: isRing, dwellSeconds: dwell))
            paths.append(PassengerRouteGraph.ServicePath(
                line: LineID(rawValue: line), pattern: nil, direction: .inbound,
                stations: stops.reversed(), runSeconds: ringRuns.reversed(), headway: headway, isRing: isRing,
                dwellSeconds: dwell))
        }
        // Points about 300 m apart on a line, so neighbours can walk.
        let metre = WorldCoordinate.unitsPerMetre
        let points = ids.map { _ in PlanPoint(x: Int64(random.below(3_000)) * metre, y: Int64(random.below(600)) * metre) }
        var walks: [StationID: [PassengerWalk]] = [:]
        for (from, origin) in ids.enumerated() {
            for (to, destination) in ids.enumerated() where to != from {
                if let walk = PassengerWalk(from: points[from], to: points[to], station: destination,
                                            linked: random.below(40) == 0) {
                    walks[origin, default: []].append(walk)
                }
            }
        }
        let closed = Set(ids.filter { _ in random.below(12) == 0 })
        return PassengerRouteGraph(paths: paths, walks: walks, closed: closed)
    }

    /// Decision 2183: asked for no route or fewer, there is none; before it
    /// the cheapest came back all the same.
    func testALimitBelowOneAsksForNoRoute() {
        let ids = (1...2).map { StationID(rawValue: $0) }
        let graph = PassengerRouteGraph(paths: (1...4).map { line in
            PassengerRouteGraph.ServicePath(
                line: LineID(rawValue: line), pattern: nil, direction: .outbound, stations: ids, runSeconds: [Int64(line) * 60],
                headway: 120, isRing: false, dwellSeconds: 30)
        })
        for choicesOnly in [false, true] {
            var searches = PassengerRouteSearches(graph: graph)
            for (limit, count) in [(0, 0), (-1, 0), (Int.min, 0), (1, 1), (2, 2)] {
                XCTAssertEqual(searches.routes(from: ids[0], to: ids[1], limit: limit, choicesOnly: choicesOnly).count, count, "\(limit)")
            }
        }
    }

    /// Every pair of stations of many random networks, asked as a plan
    /// asks them, one origin after another.
    func testEveryPairHasTheRoutesAPlainSearchFinds() {
        check(seed: 0xA0_2026_1027, graphs: 24, ties: false)
    }

    /// The same where many routes cost the same to the second and some
    /// rides take no time at all, so that the tie-breaks, down to the
    /// order labels were made in, decide.
    func testTheSameWhereRoutesTie() {
        check(seed: 0x2026_1102, graphs: 24, ties: true)
    }

    /// Lines that share long stretches of track, as Kansai's do: a route
    /// has many rides, and banning one after another finds the same next
    /// route (decision 1889's rides that every route in the time takes all
    /// or none of).
    func testTheSameWhereLinesShareLongStretches() {
        var random = SplitMix64(seed: 0x2026_1223)
        var routes = 0
        for round in 0..<6 {
            let graph = corridors(&random, lines: 3 + round % 2, length: 9, ties: round % 2 == 1)
            routes += check(graph, stations: graph.lookup.calls.count, origins: 5, random: &random)
        }
        XCTAssertGreaterThan(routes, 1_000)
    }

    /// Decision 1889: the second and third routes of a pair of stations
    /// take a few searches with rides banned, however long its lines are
    /// and however many of them the network joins, and all of them together
    /// stay near the routes they are after: fewer labels than one search
    /// over the whole network makes. Counted, not timed: before the
    /// decision every ride of the first and the second route was a search
    /// over the whole network (85 for a pair of Kansai's sixteen lines).
    func testTheWorkForAPairDoesNotGrowWithTheNetwork() {
        func work(lines: Int, length: Int) -> (searches: Double, labels: Double, states: Double) {
            var random = SplitMix64(seed: 0x2026_1224)
            let graph = corridors(&random, lines: lines, length: length, ties: false)
            var searches = PassengerRouteSearches(graph: graph)
            let ids = (1...graph.lookup.calls.count).map { StationID(rawValue: $0) }
            var pairs = 0
            for origin in stride(from: 0, to: ids.count, by: 7).map({ ids[$0] }) {
                for destination in ids where !searches.routes(from: origin, to: destination, limit: 3, choicesOnly: true).isEmpty { pairs += 1 }
            }
            XCTAssertGreaterThan(pairs, 100)
            return (Double(searches.boundedSearches) / Double(pairs), Double(searches.boundedLabels) / Double(pairs),
                    Double(2 * graph.lookup.nodeSlot.count))
        }
        let small = work(lines: 4, length: 12), large = work(lines: 12, length: 40)
        XCTAssertGreaterThan(large.states, 8 * small.states)
        XCTAssertLessThan(large.searches, 5)
        XCTAssertLessThan(large.labels, large.states / 8)
    }

    private func check(seed: UInt64, graphs: Int, ties: Bool, file: StaticString = #filePath, line: UInt = #line) {
        var random = SplitMix64(seed: seed)
        var routes = 0
        for _ in 0..<graphs {
            let stations = 6 + random.below(14)
            let graph = graph(&random, stations: stations, ties: ties)
            routes += check(graph, stations: stations, random: &random, file: file, line: line)
        }
        XCTAssertGreaterThan(routes, 40 * graphs, "most pairs have a route", file: file, line: line)
    }

    /// Every pair of `graph` from every station, or from `origins` of them;
    /// how many routes a plain search found.
    private func check(_ graph: PassengerRouteGraph, stations: Int, origins: Int = .max, random: inout SplitMix64,
                       file: StaticString = #filePath, line: UInt = #line) -> Int {
        var searches = PassengerRouteSearches(graph: graph)
        let ids = (1...stations).map { StationID(rawValue: $0) }
        var routes = 0
        for origin in ids.shuffled(using: &random).prefix(origins) {
            for destination in ids.shuffled(using: &random) where destination != origin {
                let plain = PlainPassengerRoutes(graph: graph).routes(from: origin, to: destination)
                routes += plain.count
                XCTAssertEqual(searches.route(from: origin, to: destination), plain.first, file: file, line: line)
                XCTAssertEqual(searches.routes(from: origin, to: destination, limit: 3, choicesOnly: false), plain,
                               "\(origin) → \(destination)", file: file, line: line)
                // Asked for choices only, what no choice may cost may differ.
                let choices = searches.routes(from: origin, to: destination, limit: 3, choicesOnly: true)
                XCTAssertEqual(Self.choices(of: choices), Self.choices(of: plain), "\(origin) → \(destination)", file: file, line: line)
            }
        }
        return routes
    }

    /// The routes `GameWorld.passengerRouteChoices(from:to:searches:)` keeps.
    private static func choices(of routes: [PassengerRoute]) -> [PassengerRoute] {
        let sorted = routes.sorted(by: passengerRoutePrecedes)
        guard let fastest = sorted.first?.totalMinutes else { return [] }
        return sorted.filter { $0.totalMinutes - fastest <= PassengerRouteChoice.allowance(fastest: fastest) && $0.legs.count <= 32 }
    }

    /// A trunk of `length` stations every line runs along part of, each
    /// line going on past it to stations of its own at both ends, both
    /// ways; some lines as an express too, that runs through every other
    /// station.
    private func corridors(_ random: inout SplitMix64, lines: Int, length: Int, ties: Bool) -> PassengerRouteGraph {
        var next = length
        var paths: [PassengerRouteGraph.ServicePath] = []
        func branch() -> [Int] {
            let own = Array((next + 1)...(next + 2 + random.below(length / 2)))
            next = own.last!
            return own
        }
        for line in 1...lines {
            let a = 1 + random.below(length / 2), b = length - random.below(length / 3)
            let calls = branch() + Array(a...b) + branch()
            let runs = (1..<calls.count).map { _ in ties ? Int64(60 * (1 + random.below(2))) : Int64(60 + random.below(200)) }
            let headway = ties ? Int64(240) : Int64(180 + random.below(900))
            func add(_ calls: [Int], _ runs: [Int64], headway: Int64) {
                for forward in [true, false] {
                    paths.append(PassengerRouteGraph.ServicePath(
                        line: LineID(rawValue: line), pattern: nil, direction: forward ? .outbound : .inbound,
                        stations: (forward ? calls : calls.reversed()).map { StationID(rawValue: $0) },
                        runSeconds: forward ? runs : runs.reversed(), headway: headway, isRing: false, dwellSeconds: 30))
                }
            }
            add(calls, runs, headway: headway)
            if random.below(3) == 0 {
                var express: [Int] = [], between: [Int64] = [], run: Int64 = 0
                for (index, call) in calls.enumerated() {
                    if index > 0 { run += runs[index - 1] }
                    guard index % 2 == 0 else { continue }
                    if index > 0 { between.append(run) }
                    express.append(call)
                    run = 0
                }
                add(express, between, headway: 2 * headway)
            }
        }
        return PassengerRouteGraph(paths: paths, walks: [:], closed: [StationID(rawValue: 1 + length / 2)])
    }
}

/// The first three routes of a pair of stations as decision 1889 found
/// them: a search over every state for each ride banned, the open label
/// that comes first looked for among all of them, each label with all its
/// legs. Slow, and short enough to check by reading it.
private struct PlainPassengerRoutes {
    let graph: PassengerRouteGraph

    private struct Label {
        var node: PassengerRouteNode
        var aboard = false
        var total: Int64
        var ride: Int64 = 0
        var wait: Int64
        var transfer: Int64 = 0
        var walk: Int64 = 0
        var changes = 0
        /// Line, first and last station of each leg, for exact ties.
        var order: [[Int]] = []
        var legs: [PassengerRouteLeg] = []
        var edges: [PassengerRideEdge] = []

        /// Whether it is popped before `other`, made after it.
        func precedes(_ other: Label) -> Bool {
            let minutes = passengerMinutesRoundingUp(total, by: 60), others = passengerMinutesRoundingUp(other.total, by: 60)
            if minutes != others { return minutes < others }
            if changes != other.changes { return changes < other.changes }
            if total != other.total { return total < other.total }
            if order != other.order { return Self.precedes(order, other.order) }
            if node != other.node { return node < other.node }
            return !aboard && other.aboard
        }

        static func precedes(_ lhs: [[Int]], _ rhs: [[Int]]) -> Bool {
            lhs.lexicographicallyPrecedes(rhs) { $0.lexicographicallyPrecedes($1) }
        }

        func dominates(_ other: Label) -> Bool {
            aboard == other.aboard && total <= other.total && changes <= other.changes
                && (total < other.total || changes < other.changes || !Self.precedes(other.order, order))
        }
    }

    private func wait(_ line: Int) -> Int64 { max(1, passengerMinutesRoundingUp(graph.paths[line].headway, by: 2)) * 60 }

    private func shortest(from origin: StationID, to destination: StationID, banning bans: Set<PassengerRideEdge>) -> (route: PassengerRoute, edges: [PassengerRideEdge])? {
        let lookup = graph.lookup
        guard let start = lookup.slot[origin], let end = lookup.slot[destination], !lookup.closed[start], !lookup.closed[end] else { return nil }
        var labels: [Label] = []
        var open: [Int] = []
        var kept: [PassengerRouteNode: [Int]] = [:]
        func offer(_ label: Label) {
            let there = kept[label.node] ?? []
            guard !there.contains(where: { labels[$0].dominates(label) }) else { return }
            kept[label.node] = there.filter { !label.dominates(labels[$0]) } + [labels.count]
            open.append(labels.count)
            labels.append(label)
        }
        for node in lookup.calls[start] { offer(Label(node: node, total: wait(node.line), wait: wait(node.line))) }
        while var index = open.first {
            for other in open where labels[other].precedes(labels[index]) { index = other }
            open.removeAll { $0 == index }
            guard kept[labels[index].node]!.contains(index) else { continue }
            let label = labels[index], node = label.node, path = graph.paths[node.line], station = path.stations[node.stop]
            if label.aboard, station == destination {
                return (PassengerRoute(legs: label.legs, rideMinutes: passengerMinutesRoundingUp(label.ride, by: 60), waitMinutes: label.wait / 60,
                                       transferSeconds: label.transfer, walkSeconds: label.walk), label.edges)
            }
            if node.stop + 1 < path.stations.count {
                let edge = PassengerRideEdge(line: node.line, from: node.stop, to: node.stop + 1, direction: node.direction)
                if !bans.contains(edge) {
                    var next = label
                    let to = path.stations[node.stop + 1], seconds = path.runSeconds[node.stop] + (label.aboard ? path.dwellSeconds : 0)
                    next.node = PassengerRouteNode(line: node.line, stop: node.stop + 1, direction: node.direction)
                    next.aboard = true
                    next.total += seconds
                    next.ride += seconds
                    next.edges.append(edge)
                    var from = station, ridden = seconds
                    if label.aboard, let last = next.legs.popLast() {
                        from = last.from
                        ridden += last.rideSeconds
                        next.order.removeLast()
                    }
                    next.legs.append(PassengerRouteLeg(line: path.line, pattern: path.pattern, direction: path.direction, from: from, to: to, rideSeconds: ridden))
                    next.order.append([path.line.rawValue, from.rawValue, to.rawValue])
                    offer(next)
                }
            }
            let slot = lookup.slot[station]!
            guard !lookup.closed[slot] else { continue }
            func board(_ other: PassengerRouteNode, transfer: Int64 = 0, walk: Int64 = 0, changes: Int) {
                var next = label
                next.node = other
                next.aboard = false
                next.total += wait(other.line) + transfer + walk
                next.wait += wait(other.line)
                next.transfer += transfer
                next.walk += walk
                next.changes += changes
                offer(next)
            }
            if path.isRing, node.stop == path.stations.count - 1 {
                board(PassengerRouteNode(line: node.line, stop: 0, direction: node.direction), changes: 0)
            }
            for other in lookup.calls[slot] where other.line != node.line {
                let sameLine = graph.paths[other.line].line == path.line
                board(other, transfer: sameLine ? 0 : PassengerTransferTier.samePlatform.penaltySeconds, changes: sameLine ? 0 : 1)
            }
            guard label.aboard else { continue }
            for walk in lookup.walks[slot] {
                for other in lookup.calls[walk.slot] { board(other, transfer: walk.penalty, walk: walk.seconds, changes: 1) }
            }
        }
        return nil
    }

    func routes(from origin: StationID, to destination: StationID) -> [PassengerRoute] {
        guard let first = shortest(from: origin, to: destination, banning: []) else { return [] }
        var selected = [first.route]
        var candidates: [(route: PassengerRoute, edges: [PassengerRideEdge], bans: Set<PassengerRideEdge>)] = []
        var chosen = (route: first.route, edges: first.edges, bans: Set<PassengerRideEdge>())
        while selected.count < 3 {
            for edge in chosen.edges {
                let bans = chosen.bans.union([edge])
                guard let found = shortest(from: origin, to: destination, banning: bans),
                      !selected.contains(found.route), !candidates.contains(where: { $0.route == found.route }) else { continue }
                candidates.append((found.route, found.edges, bans))
            }
            guard !candidates.isEmpty else { break }
            candidates.sort { passengerRoutePrecedes($0.route, $1.route) }
            chosen = candidates.removeFirst()
            selected.append(chosen.route)
        }
        return selected
    }
}

private extension Array {
    func shuffled(using random: inout SplitMix64) -> [Element] {
        var copy = self
        guard copy.count > 1 else { return copy }
        for index in stride(from: copy.count - 1, to: 0, by: -1) {
            copy.swapAt(index, random.below(index + 1))
        }
        return copy
    }
}
