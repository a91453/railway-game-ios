import Foundation
@testable import GameCore
import XCTest

/// Decision 1404 (REVIEW-L52 P3-2, `LANE-LOOKUP-LINEAR`): the lane of the
/// runs that call at a list of stops (decision 1304) is looked up in a
/// table of the line's run index (``LineRunIndex/lanes``) rather than found
/// by going through every run. Nothing it answers changes: here every
/// answer from the index is set beside the answer going through every run
/// gives (``ServiceLine/lane(calling:)``, and that rule written out again
/// below), for lines of one lane, of several, of none, for runs no line
/// could hold (two lanes for one list of stops, times that do not fit,
/// ends far apart, a way round a ring beside a lane), for a timetable of
/// 504 runs and for generated runs; and a leg's preference is the same
/// asked with the index and without.
final class LineRunIndexLaneLookupTests: XCTestCase {
    // MARK: - Lines and runs

    /// A line of `count` stops (stations 1 to `count`) with `runs`, set as
    /// they are: whether the line can have them is not asked, so a test
    /// can give it runs no command would.
    static func line(stops count: Int = 6, runs: [LineRun], ring: Bool = false) -> ServiceLine {
        var line = ServiceLine(id: LineID(rawValue: 1), name: "Main", stops: (1...count).map { StationID(rawValue: $0) })
        line.isRing = ring
        line.runs = runs
        line.runDays = Array(repeating: nil, count: runs.count)
        return line
    }

    /// `count` times three minutes apart from second `start`.
    static func times(_ count: Int, from start: Int64 = 600) -> [LineRunTime] {
        (0..<max(0, count)).map { call -> LineRunTime in
            let second = start + Int64(call) * 180
            return LineRunTime(arrival: second, departure: second)
        }
    }

    /// A run from stop `from` to stop `to` passing `passes`, of `lane`,
    /// leaving at second `start`: a time for each stop it runs through but
    /// those it passes, or `count` times when given.
    static func run(_ from: Int, _ to: Int, passes: [Int] = [], lane: RunLane? = nil, at start: Int64 = 600, times count: Int? = nil, way: RingDirection? = nil) -> LineRun {
        LineRun(from: from, to: to, times: times(count ?? abs(to - from) + 1 - passes.count, from: start), way: way, passes: passes, lane: lane)
    }

    /// ``ServiceLine/lane(calling:)`` as decision 1304 wrote it, written
    /// out again: the lane of the first run that leaves the first stop of
    /// `order`, ends at its last, has as many times as it has stops and
    /// calls at them in that order.
    static func scanned(_ line: ServiceLine, calling order: [Int]) -> RunLane? {
        guard let first = order.first, let last = order.last else { return nil }
        for run in line.runs where run.from == first && run.to == last && run.times.count == order.count && run.calls(stopCount: line.stops.count) == order {
            return run.lane
        }
        return nil
    }

    /// What to ask of `line`: no stops, one stop, the stops each of its
    /// runs calls at, and lists near them that no run may call at: the
    /// same stops backwards, without their last, without their first,
    /// without their second, and every stop between the run's ends.
    static func orders(for line: ServiceLine) -> [[Int]] {
        var orders: [[Int]] = [[], [0], [line.stops.count - 1]]
        for run in line.runs {
            let calls = run.calls(stopCount: line.stops.count)
            orders.append(calls)
            orders.append(Array(calls.reversed()))
            orders.append(Array(calls.dropLast()))
            orders.append(Array(calls.dropFirst()))
            if calls.count > 2 { orders.append([calls[0]] + Array(calls.dropFirst(2))) }
            orders.append(run.from < run.to ? Array(run.from...run.to) : Array((run.to...run.from).reversed()))
        }
        return orders
    }

    /// Sets the lane of each of `orders` from the index of `service`'s
    /// runs beside the lane going through every run finds, both as the
    /// line finds it and as written out here. Returns how many had a lane.
    @discardableResult
    private func compare(_ service: ServiceLine, calling orders: [[Int]], _ label: String, file: StaticString = #filePath, line: UInt = #line) -> Int {
        let index = LineRunIndex(service.runs)
        var laned = 0
        for order in orders {
            let scanned = Self.scanned(service, calling: order)
            XCTAssertEqual(service.lane(calling: order), scanned, "\(label): going through every run, calling \(order)", file: file, line: line)
            XCTAssertEqual(service.lane(calling: order, index: index), scanned, "\(label): from the index, calling \(order)", file: file, line: line)
            if scanned != nil { laned += 1 }
        }
        return laned
    }

    // MARK: - No lane

    /// A line whose runs have no lane keeps no table and answers none,
    /// whatever is asked: the 400 runs of `LineRunIndexTests`, a line with
    /// no runs, and runs whose stops could not even be listed (the table
    /// is not built from them: one look at each run's lane).
    func testALineWhoseRunsHaveNoLaneKeepsNothingAndAnswersNone() {
        let runs = LineRunIndexTests.runs
        XCTAssertEqual(runs.count, 400)
        let line = Self.line(stops: 4, runs: runs)
        XCTAssertTrue(line.canHave(runs))
        let index = LineRunIndex(runs)
        XCTAssertTrue(index.lanes.isEmpty)
        XCTAssertFalse(index.lanesGoThroughEveryRun)
        let orders = Self.orders(for: line)
        XCTAssertEqual(compare(line, calling: orders, "400 runs of no lane"), 0)
        for order in orders { XCTAssertNil(line.lane(calling: order, index: index)) }

        let found = LineRunIndex.laneTable(of: runs)
        XCTAssertTrue(found.byCalls.isEmpty)
        XCTAssertFalse(found.goThroughEveryRun)

        let empty = Self.line(runs: [])
        XCTAssertTrue(LineRunIndex([]).lanes.isEmpty)
        XCTAssertFalse(LineRunIndex([]).lanesGoThroughEveryRun)
        XCTAssertEqual(compare(empty, calling: [[], [0], [0, 1], [0, 1, 2, 3, 4, 5]], "no runs"), 0)

        // A ring's runs, each with a way round and none with a lane: as
        // every ring's are.
        let laps = [Self.run(0, 0, times: 7, way: .inner), Self.run(3, 3, times: 7, way: .outer), Self.run(4, 1, times: 4, way: .inner)]
        let ring = Self.line(runs: laps, ring: true)
        XCTAssertTrue(ring.canHave(laps))
        XCTAssertTrue(LineRunIndex(laps).lanes.isEmpty)
        XCTAssertFalse(LineRunIndex(laps).lanesGoThroughEveryRun)
        XCTAssertEqual(compare(ring, calling: Self.orders(for: ring) + [[4, 5, 0, 1], [0, 1, 2, 3, 4, 5, 0]], "a ring"), 0)

        // Ends so far apart that the stops between could not be listed.
        let apart = [
            LineRun(from: 0, to: .max, times: Self.times(3)),
            LineRun(from: .min, to: .max, times: Self.times(3)),
            Self.run(0, 3),
        ]
        let odd = Self.line(runs: apart)
        XCTAssertTrue(LineRunIndex(apart).lanes.isEmpty)
        XCTAssertEqual(compare(odd, calling: [[], [0], [0, .max], [.min, .max], [0, 1, 2, 3]], "ends far apart, no lane"), 0)
    }

    // MARK: - One lane and several

    /// Every run of one lane: each list of stops a run calls at has that
    /// lane, and no other list has one.
    func testALineOfOneLane() {
        let runs = [Self.run(0, 4, lane: .local), Self.run(4, 0, lane: .local, at: 1_200), Self.run(0, 2, lane: .local, at: 2_400), Self.run(0, 4, lane: .local, at: 3_600)]
        let line = Self.line(stops: 5, runs: runs)
        XCTAssertTrue(line.canHave(runs))
        let index = LineRunIndex(runs)
        XCTAssertFalse(index.lanesGoThroughEveryRun)
        XCTAssertEqual(index.lanes, [[0, 1, 2, 3, 4]: .local, [4, 3, 2, 1, 0]: .local, [0, 1, 2]: .local])
        XCTAssertEqual(line.lane(calling: [0, 1, 2, 3, 4], index: index), .local)
        XCTAssertEqual(line.lane(calling: [0, 1, 2], index: index), .local)
        XCTAssertNil(line.lane(calling: [0, 1, 2, 3], index: index), "no run calls so")
        XCTAssertNil(line.lane(calling: [2, 1, 0], index: index), "no run calls so")
        XCTAssertNil(line.lane(calling: [], index: index))
        XCTAssertNil(line.lane(calling: [0], index: index))
        XCTAssertGreaterThanOrEqual(compare(line, calling: Self.orders(for: line), "one lane"), 4, "each run by its own stops")
    }

    /// Several lanes on one line, as a four-track line has: stopping runs,
    /// fast runs passing stops, runs of no lane. Runs with the same ends
    /// are told apart by the stops they call at, and runs with the same
    /// ends and as many calls by which stops those are.
    func testALineOfSeveralLanesTellsRunsApartByTheirStops() {
        let runs = [
            Self.run(0, 4, lane: .local),                                    // 0, 1, 2, 3, 4
            Self.run(0, 4, passes: [2], lane: .express, at: 900),            // 0, 1, 3, 4
            Self.run(0, 4, passes: [1], lane: .express, at: 1_200),          // 0, 2, 3, 4: the same ends and count
            Self.run(0, 4, passes: [1, 2, 3], lane: .express, at: 1_500),    // 0, 4
            Self.run(0, 2, at: 1_800),                                       // 0, 1, 2: of no lane
            Self.run(4, 0, lane: .local, at: 2_100),                         // 4, 3, 2, 1, 0
            Self.run(4, 0, passes: [3, 1], lane: .express, at: 2_400),       // 4, 2, 0
            Self.run(0, 4, lane: .local, at: 2_700),                         // 0, 1, 2, 3, 4 again
            Self.run(1, 3, passes: [2], at: 3_000),                          // 1, 3: of no lane
        ]
        let line = Self.line(stops: 5, runs: runs)
        XCTAssertTrue(line.canHave(runs), "runs a command could set")
        let index = LineRunIndex(runs)
        XCTAssertFalse(index.lanesGoThroughEveryRun)
        let expected: [[Int]: RunLane] = [
            [0, 1, 2, 3, 4]: .local, [0, 1, 3, 4]: .express, [0, 2, 3, 4]: .express, [0, 4]: .express,
            [4, 3, 2, 1, 0]: .local, [4, 2, 0]: .express,
        ]
        XCTAssertEqual(index.lanes, expected, "the lists whose runs have a lane, and no other")
        for (order, lane) in expected {
            XCTAssertEqual(line.lane(calling: order, index: index), lane, "calling \(order)")
        }
        XCTAssertNil(line.lane(calling: [0, 1, 2], index: index), "a run of no lane")
        XCTAssertNil(line.lane(calling: [1, 3], index: index), "a run of no lane")
        XCTAssertNil(line.lane(calling: [0, 1, 4], index: index), "the ends of four runs and the stops of none")
        XCTAssertNil(line.lane(calling: [0, 2], index: index))
        XCTAssertNil(line.lane(calling: [4, 0], index: index), "the fast run the other way")
        XCTAssertGreaterThanOrEqual(compare(line, calling: Self.orders(for: line), "several lanes"), 7, "each run of a lane by its own stops")
        // The runs in another order are the same table: each list of
        // stops has one lane.
        XCTAssertEqual(LineRunIndex(Array(runs.reversed())).lanes, expected)
    }

    // MARK: - Runs no line could hold

    /// Runs that call at the same stops with different lanes, which no
    /// line can have: the first of them in the runs' order is the one
    /// taken, a run of no lane before a run of a lane too.
    func testTheFirstRunThatCallsSoIsTheOneTaken() {
        let calls = [0, 1, 2, 3]
        let cases: [(first: RunLane?, second: RunLane?, taken: RunLane?)] = [
            (nil, .express, nil), (.express, nil, .express), (.local, .express, .local), (.express, .local, .express), (nil, nil, nil),
        ]
        for (first, second, taken) in cases {
            let label = "\(String(describing: first)) then \(String(describing: second))"
            let runs = [Self.run(0, 3, lane: first), Self.run(0, 3, lane: second, at: 3_600), Self.run(0, 3, passes: [1], lane: .local, at: 7_200)]
            let line = Self.line(runs: runs)
            XCTAssertEqual(line.canHave(runs), first == second, label)
            let index = LineRunIndex(runs)
            XCTAssertFalse(index.lanesGoThroughEveryRun, label)
            XCTAssertEqual(index.lanes[calls], taken, label)
            XCTAssertEqual(line.lane(calling: calls, index: index), taken, label)
            XCTAssertEqual(line.lane(calling: calls), taken, label)
            XCTAssertEqual(line.lane(calling: [0, 2, 3], index: index), .local, label)
            compare(line, calling: Self.orders(for: line), label)
        }
    }

    /// A run going through every run never takes is not in the table, and
    /// does not hide the run after it that is taken: one with a time too
    /// few or too many or none, one that passes its own first or last
    /// stop. A run that passes a stop it does not run through, or one stop
    /// twice, calls as if it did not, and is taken; so is a run of one
    /// stop.
    func testARunNeverTakenIsNotInTheTable() {
        let unfit = [
            Self.run(0, 3, lane: .express, times: 3),
            Self.run(0, 3, lane: .express, times: 0),
            Self.run(0, 3, lane: .express, times: 5),
            Self.run(0, 3, lane: .local, at: 3_600),
        ]
        let first = Self.line(runs: unfit)
        XCTAssertEqual(LineRunIndex(unfit).lanes, [[0, 1, 2, 3]: .local])
        XCTAssertEqual(first.lane(calling: [0, 1, 2, 3], index: LineRunIndex(unfit)), .local)
        XCTAssertGreaterThanOrEqual(compare(first, calling: Self.orders(for: first) + [[0, 1, 2], [0, 1, 2, 3, 4]], "times that do not fit"), 1)

        let ends = [
            LineRun(from: 0, to: 3, times: Self.times(3), passes: [0], lane: .express),   // calls at 1, 2, 3 and leaves 0
            LineRun(from: 0, to: 3, times: Self.times(3), passes: [3], lane: .express),   // calls at 0, 1, 2 and ends at 3
            Self.run(1, 3, lane: .local, at: 3_600),
        ]
        let second = Self.line(runs: ends)
        XCTAssertEqual(LineRunIndex(ends).lanes, [[1, 2, 3]: .local])
        XCTAssertNil(second.lane(calling: [0, 1, 2], index: LineRunIndex(ends)))
        XCTAssertGreaterThanOrEqual(compare(second, calling: Self.orders(for: second), "a first or last stop passed"), 1)

        let loose = [
            Self.run(0, 3, passes: [5], lane: .express, times: 4),      // passes a stop it does not run through
            Self.run(0, 3, lane: .local, at: 3_600),
            Self.run(0, 3, passes: [2, 2], lane: .local, at: 7_200, times: 3),   // passes one stop twice
            Self.run(2, 2, lane: .express, at: 9_000),                  // one stop
        ]
        let third = Self.line(runs: loose)
        XCTAssertFalse(third.canHave(loose))
        XCTAssertEqual(LineRunIndex(loose).lanes, [[0, 1, 2, 3]: .express, [0, 1, 3]: .local, [2]: .express])
        XCTAssertEqual(third.lane(calling: [2], index: LineRunIndex(loose)), .express, "a run of one stop")
        XCTAssertGreaterThanOrEqual(compare(third, calling: Self.orders(for: third) + [[2], [3], [2, 2]], "passes that pass nothing"), 3)
    }

    /// Runs whose ends are so far apart that the stops between could not
    /// be listed are never taken (they have no time for each) and are
    /// passed over without listing them; the runs beside them are found.
    func testEndsFarApartAreNeverListed() {
        let runs = [
            LineRun(from: 0, to: .max, times: Self.times(3), lane: .express),
            LineRun(from: .min, to: .max, times: Self.times(3), lane: .express),
            LineRun(from: .max, to: .min, times: Self.times(3), lane: .express),
            LineRun(from: .max, to: 0, times: Self.times(3), passes: [7, 8], lane: .express),
            Self.run(0, 3, lane: .local),
        ]
        let line = Self.line(runs: runs)
        let index = LineRunIndex(runs)
        XCTAssertFalse(index.lanesGoThroughEveryRun)
        XCTAssertEqual(index.lanes, [[0, 1, 2, 3]: .local])
        XCTAssertEqual(line.lane(calling: [0, 1, 2, 3], index: index), .local)
        // None of these has three stops, so going through every run lists
        // no run's stops either.
        XCTAssertEqual(compare(line, calling: [[], [0], [0, .max], [.min, .max], [.max, .min], [.max, 0], [0, 1, 2, 3], [3, 2, 1, 0]], "ends far apart"), 1)
    }

    /// A lane beside a way round a ring, which no line can have: a ring's
    /// run calls round its line's stops, which the runs alone do not say,
    /// so the table is not used and every run is gone through as before.
    /// The same runs on lines of six and of eight stops have different
    /// lanes, and one index of them answers each as its line does.
    func testALaneBesideAWayRoundARingIsFoundGoingThroughEveryRun() {
        let runs = [
            Self.run(4, 1, lane: .express, times: 4, way: .inner),   // round six stops: 4, 5, 0, 1
            Self.run(0, 3, lane: .local, at: 3_600),
        ]
        let index = LineRunIndex(runs)
        XCTAssertTrue(index.lanesGoThroughEveryRun)
        XCTAssertTrue(index.lanes.isEmpty)
        let six = Self.line(stops: 6, runs: runs, ring: true), eight = Self.line(stops: 8, runs: runs, ring: true)
        XCTAssertFalse(six.canHave(runs))
        XCTAssertEqual(six.lane(calling: [4, 5, 0, 1], index: index), .express)
        XCTAssertNil(eight.lane(calling: [4, 5, 0, 1], index: index), "round eight stops it calls at six, with four times")
        XCTAssertNil(eight.lane(calling: [4, 5, 6, 7, 0, 1], index: index))
        XCTAssertNil(six.lane(calling: [4, 3, 2, 1], index: index), "the stops a run of no way would call at")
        XCTAssertEqual(six.lane(calling: [0, 1, 2, 3], index: index), .local)
        XCTAssertEqual(eight.lane(calling: [0, 1, 2, 3], index: index), .local)
        XCTAssertGreaterThanOrEqual(compare(six, calling: Self.orders(for: six) + [[4, 3, 2, 1]], "six stops"), 2, "both runs by their own stops")
        XCTAssertGreaterThanOrEqual(compare(eight, calling: Self.orders(for: eight) + [[4, 5, 0, 1], [4, 3, 2, 1]], "eight stops"), 1, "the run of no way by its own stops")
    }

    // MARK: - A timetable

    /// The line of twelve stops and the fourteen kinds of run of
    /// ``timetable``: both ways, stopping runs the whole line and each
    /// half (the stopping lane), rapid runs the whole line and the first
    /// half and a run calling only at the ends and the middle (the fast
    /// lane), and a shuttle of no lane. As (from, to, passes, lane).
    static let kinds: [(from: Int, to: Int, passes: [Int], lane: RunLane?)] = [
        (0, 11, [], .local), (0, 6, [], .local), (6, 11, [], .local),
        (0, 11, [2, 4, 5, 8, 10], .express), (0, 6, [2, 4, 5], .express), (0, 11, [1, 2, 3, 4, 5, 7, 8, 9, 10], .express),
        (3, 9, [], nil),
        (11, 0, [], .local), (6, 0, [], .local), (11, 6, [], .local),
        (11, 0, [10, 8, 5, 4, 2], .express), (6, 0, [5, 4, 2], .express), (11, 0, [10, 9, 8, 7, 5, 4, 3, 2, 1], .express),
        (9, 3, [], nil),
    ]

    /// 504 runs: every twenty minutes from 05:00, 36 times, a run of each
    /// of ``kinds``, a minute apart.
    static var timetable: [LineRun] {
        (0..<36).flatMap { round -> [LineRun] in
            kinds.enumerated().map { place, kind in
                run(kind.from, kind.to, passes: kind.passes, lane: kind.lane, at: 18_000 + Int64(round) * 1_200 + Int64(place) * 60)
            }
        }
    }

    /// A timetable the size of a real one, 504 runs of fourteen kinds: the
    /// table has the twelve kinds of a lane, every run's stops have the
    /// run's own lane, lists near them have the lane going through every
    /// run finds, and the index a memo keeps answers the same each time.
    func testATimetableOfFiveHundredRunsAnswersFromTheIndexAsGoingThroughEveryRun() {
        let runs = Self.timetable
        XCTAssertEqual(runs.count, 504)
        let line = Self.line(stops: 12, runs: runs)
        XCTAssertTrue(line.canHave(runs), "a timetable a command could set")
        let index = LineRunIndex(runs)
        XCTAssertFalse(index.lanesGoThroughEveryRun)
        XCTAssertEqual(index.lanes.count, 12)
        XCTAssertEqual(index.lanes.values.count { $0 == .local }, 6)
        XCTAssertEqual(index.lanes.values.count { $0 == .express }, 6)
        XCTAssertEqual(index.lanes[[0, 6, 11]], .express)
        XCTAssertEqual(index.lanes[[0, 1, 3, 6, 7, 9, 11]], .express)
        XCTAssertEqual(index.lanes[[11, 9, 7, 6, 3, 1, 0]], .express)
        XCTAssertEqual(index.lanes[Array(0...11)], .local)
        XCTAssertNil(index.lanes[Array(3...9)], "the shuttle has no lane")
        for (place, run) in runs.enumerated() {
            let calls = line.calls(of: run)
            XCTAssertEqual(line.lane(calling: calls, index: index), run.lane, "run \(place)")
            XCTAssertEqual(line.lane(calling: calls), run.lane, "run \(place)")
        }
        let laned = compare(line, calling: Self.orders(for: line), "504 runs")
        XCTAssertGreaterThanOrEqual(laned, 36 * 12, "each run of a lane by its own stops")

        // The index a memo keeps: the same one while the runs are the
        // same, with the same table, and the same answers asked again.
        var paths = GameWorld.PathMemo()
        let kept = paths.runIndex(of: line)
        XCTAssertTrue(kept === paths.runIndex(of: line))
        XCTAssertEqual(kept.lanes, index.lanes)
        for order in [[0, 6, 11], Array(0...11), Array(3...9), [0, 11], []] {
            let found = line.lane(calling: order, index: paths.runIndex(of: line))
            XCTAssertEqual(found, Self.scanned(line, calling: order), "calling \(order)")
            XCTAssertEqual(line.lane(calling: order, index: paths.runIndex(of: line)), found, "asked again, calling \(order)")
        }
        // In another order, the same table: each list of stops has one lane.
        XCTAssertEqual(LineRunIndex(Array(runs.reversed())).lanes, index.lanes)
    }

    /// The index a memo keeps is of the line's runs still: with other runs
    /// (the lanes changed, taken away, the runs gone) it is worked out
    /// again, and the answers are those of the runs asked about, never of
    /// the runs before.
    func testTheIndexAMemoKeepsFollowsTheLinesRuns() {
        let runs = Self.timetable
        let line = Self.line(stops: 12, runs: runs)
        var paths = GameWorld.PathMemo()
        let first = paths.runIndex(of: line)
        XCTAssertEqual(line.lane(calling: [0, 6, 11], index: first), .express)
        XCTAssertEqual(line.lane(calling: Array(0...11), index: first), .local)

        // The two lanes the other way round.
        var swapped = line
        swapped.runs = runs.map { run in
            LineRun(from: run.from, to: run.to, times: run.times, days: run.days, way: run.way, passes: run.passes,
                    lane: run.lane.map { (lane: RunLane) -> RunLane in lane == .local ? .express : .local })
        }
        let second = paths.runIndex(of: swapped)
        XCTAssertFalse(first === second, "other runs: worked out again")
        XCTAssertTrue(second === paths.runIndex(of: swapped))
        XCTAssertEqual(swapped.lane(calling: [0, 6, 11], index: second), .local)
        XCTAssertEqual(swapped.lane(calling: Array(0...11), index: second), .express)
        compare(swapped, calling: Self.orders(for: swapped), "the lanes the other way round")

        // No lane at all: nothing kept.
        var plain = line
        plain.runs = runs.map { LineRun(from: $0.from, to: $0.to, times: $0.times, days: $0.days, way: $0.way, passes: $0.passes) }
        let third = paths.runIndex(of: plain)
        XCTAssertFalse(second === third)
        XCTAssertTrue(third.lanes.isEmpty)
        XCTAssertNil(plain.lane(calling: [0, 6, 11], index: third))
        XCTAssertNil(plain.lane(calling: Array(0...11), index: third))

        // No runs.
        var bare = line
        bare.runs = []
        XCTAssertNil(bare.lane(calling: [0, 6, 11], index: paths.runIndex(of: bare)))

        // The first runs again: theirs again.
        let again = paths.runIndex(of: line)
        XCTAssertEqual(again.runs, runs)
        XCTAssertEqual(line.lane(calling: [0, 6, 11], index: again), .express)
        XCTAssertEqual(line.lane(calling: Array(0...11), index: again), .local)
    }

    // MARK: - Generated runs

    /// Differential over generated runs: lines of three to seven stops
    /// with up to forty runs of generated ends (some of one stop), passes
    /// (some of stops they do not run through, or of their own ends),
    /// times (some too few or too many), lanes and, on some lines, ways
    /// round a ring; asked for the stops of every run, lists near them
    /// and generated lists. The lane from the index is the lane going
    /// through every run finds, every time.
    func testGeneratedRunsAnswerFromTheIndexAsGoingThroughEveryRun() {
        var random = SplitMix64(seed: 0x1404_1A4E_100C_0DE5)
        var asked = 0, laned = 0, passedOver = 0, goneThrough = 0, tables = 0
        for round in 0..<300 {
            let stopCount = 3 + random.below(5)
            let ringed = random.below(8) == 0
            let lanes: [RunLane?] = random.below(6) == 0 ? [nil] : [nil, .local, .express]
            var runs: [LineRun] = []
            for _ in 0..<(1 + random.below(40)) {
                let from = random.below(stopCount)
                var to = random.below(stopCount)
                if to == from, random.below(4) != 0 { to = (from + 1) % stopCount }
                var way: RingDirection?
                if ringed, random.below(2) == 0 { way = random.below(2) == 0 ? .inner : .outer }
                var passes: [Int] = []
                if random.below(3) == 0 {
                    for _ in 0..<(1 + random.below(2)) { passes.append(random.below(stopCount)) }
                }
                var count = LineRun(from: from, to: to, times: [], way: way, passes: passes).calls(stopCount: stopCount).count
                if random.below(8) == 0 { count += random.below(2) == 0 ? 1 : -1 }
                let start = Int64(random.below(1_000)) * 60
                runs.append(LineRun(from: from, to: to, times: Self.times(count, from: start), way: way, passes: passes, lane: random.element(of: lanes)))
            }
            let line = Self.line(stops: stopCount, runs: runs, ring: ringed)
            var orders = Self.orders(for: line)
            for _ in 0..<10 {
                var order: [Int] = []
                for _ in 0..<random.below(stopCount + 1) { order.append(random.below(stopCount)) }
                orders.append(order)
            }
            let index = LineRunIndex(runs)
            if index.lanesGoThroughEveryRun { goneThrough += 1 }
            if !index.lanes.isEmpty { tables += 1 }
            for order in orders {
                let scanned = Self.scanned(line, calling: order)
                XCTAssertEqual(line.lane(calling: order), scanned, "round \(round): going through every run, calling \(order)")
                XCTAssertEqual(line.lane(calling: order, index: index), scanned, "round \(round): from the index, calling \(order)")
                asked += 1
                if scanned != nil {
                    laned += 1
                } else if runs.contains(where: { $0.lane != nil && $0.calls(stopCount: stopCount) == order }) {
                    passedOver += 1
                }
            }
        }
        XCTAssertGreaterThan(asked, 10_000, "little was asked")
        XCTAssertGreaterThan(laned, 0, "no list of stops ever had a lane")
        XCTAssertGreaterThan(passedOver, 0, "no run of a lane was ever passed over for a run before it or for its times")
        XCTAssertGreaterThan(tables, 0, "no line ever kept a table")
        XCTAssertGreaterThan(goneThrough, 0, "no line ever had a lane beside a way round a ring")
    }

    // MARK: - A leg's preference

    /// On the four-track line of `QuadTrackLaneTests` (a stopping and a
    /// fast run that both call at A and then B, the leg with a preference
    /// for each lane): every leg's preference of both trains asked with
    /// the index kept in a memo is the one asked going through every run,
    /// one leg at a time and all at once; a leg with no lane's preference
    /// never has the runs indexed for it; and with the line's runs
    /// changed, the same memo answers for the runs asked about.
    func testALegsPreferenceWithTheIndexIsTheOneGoingThroughEveryRun() throws {
        for expressOuter in [true, false] {
            let label = "expressOuter \(expressOuter)"
            var world = try QuadTrackLaneTests.world(expressOuter: expressOuter)
            // 00:09: both sent out, neither gone.
            try world.advance(ticks: 9)
            let main = QuadTrackLaneTests.main
            let line = try XCTUnwrap(world.line(id: main))
            let fast = try XCTUnwrap(world.train(id: QuadTrackLaneTests.fast)), slow = try XCTUnwrap(world.train(id: QuadTrackLaneTests.slow))
            XCTAssertEqual(fast.timetable.count, 3, label)
            XCTAssertEqual(slow.timetable.count, 4, label)
            let rows = QuadTrackLaneTests.eastRows(expressOuter: expressOuter)

            // A leg with no lane's preference: the lane is never asked
            // for, so the runs are not indexed for it.
            var untouched = GameWorld.PathMemo()
            XCTAssertEqual(world.routePreference(for: fast, from: 1, to: 2, paths: &untouched)?.platform, QuadTrackLaneTests.platform(QuadTrackLaneTests.d, row: rows.express), label)
            XCTAssertNil(untouched.runIndexes[main], "\(label): a leg of no lane's preference had the runs indexed")
            XCTAssertEqual(world.routePreference(for: fast, from: 0, to: 1, paths: &untouched)?.lane, .express, label)
            XCTAssertNotNil(untouched.runIndexes[main], "\(label): a leg with a lane's preference reads the index")

            var paths = GameWorld.PathMemo()
            for train in [fast, slow] {
                let count = train.timetable.count
                for from in 0...count {
                    for to in 0...count {
                        let scanned = world.routePreference(for: train, from: from, to: to)
                        XCTAssertEqual(world.routePreference(for: train, from: from, to: to, paths: &paths), scanned, "\(label): train \(train.id), leg \(from) to \(to)")
                        XCTAssertEqual(world.routePreference(for: train, on: line, from: from, to: to, paths: &paths), scanned, "\(label): train \(train.id), leg \(from) to \(to), on its line")
                    }
                }
                XCTAssertEqual(world.legRoutePreferences(for: train, on: line, paths: &paths), world.legRoutePreferences(for: train, on: line), "\(label): train \(train.id), every leg")
            }
            // As decision 1304 has them: each to its own lane's platform
            // at B, and on from there by the preferences of no lane.
            XCTAssertEqual(world.routePreference(for: fast, from: 0, to: 1, paths: &paths)?.platform, QuadTrackLaneTests.platform(QuadTrackLaneTests.b, row: rows.express), label)
            XCTAssertEqual(world.routePreference(for: fast, from: 0, to: 1, paths: &paths)?.lane, .express, label)
            XCTAssertEqual(world.routePreference(for: slow, from: 0, to: 1, paths: &paths)?.platform, QuadTrackLaneTests.platform(QuadTrackLaneTests.b, row: rows.local), label)
            XCTAssertEqual(world.routePreference(for: slow, from: 0, to: 1, paths: &paths)?.lane, .local, label)
            XCTAssertEqual(world.routePreference(for: slow, from: 1, to: 2, paths: &paths)?.lane, .local, label)
            XCTAssertNil(world.routePreference(for: slow, from: 2, to: 3, paths: &paths)?.lane, label)
            XCTAssertEqual(world.legRoutePreferences(for: fast, on: line, paths: &paths).map { $0?.platform },
                           [QuadTrackLaneTests.platform(QuadTrackLaneTests.b, row: rows.express), QuadTrackLaneTests.platform(QuadTrackLaneTests.d, row: rows.express), nil], label)

            // The line's runs with the lanes the other way round, asked of
            // the same memo: the fast train's calls are now the stopping
            // lane's. Then with no lane: neither lane's preference.
            let before = try XCTUnwrap(paths.runIndexes[main])
            XCTAssertEqual(before.lanes, [[0, 1, 2, 3]: .local, [0, 1, 3]: .express], label)
            var swapped = line
            swapped.runs = QuadTrackLaneTests.runs(localLane: .express, expressLane: .local)
            XCTAssertEqual(world.routePreference(for: fast, on: swapped, from: 0, to: 1, paths: &paths), world.routePreference(for: fast, on: swapped, from: 0, to: 1), label)
            XCTAssertEqual(world.routePreference(for: fast, on: swapped, from: 0, to: 1, paths: &paths)?.lane, .local, label)
            XCTAssertEqual(world.routePreference(for: slow, on: swapped, from: 0, to: 1, paths: &paths)?.lane, .express, label)
            let after = try XCTUnwrap(paths.runIndexes[main])
            XCTAssertFalse(before === after, "\(label): other runs, the same index")
            XCTAssertEqual(after.lanes, [[0, 1, 2, 3]: .express, [0, 1, 3]: .local], label)
            var plain = line
            plain.runs = QuadTrackLaneTests.runs(localLane: nil, expressLane: nil)
            XCTAssertNil(world.routePreference(for: fast, on: plain, from: 0, to: 1, paths: &paths), label)
            XCTAssertNil(world.routePreference(for: fast, on: plain, from: 0, to: 1), label)
            XCTAssertEqual(world.legRoutePreferences(for: slow, on: plain, paths: &paths), world.legRoutePreferences(for: slow, on: plain), label)
            XCTAssertEqual(paths.runIndexes[main]?.lanes.isEmpty, true, label)
            // And the line's own runs again.
            XCTAssertEqual(world.routePreference(for: fast, on: line, from: 0, to: 1, paths: &paths)?.lane, .express, label)
            XCTAssertEqual(world.routePreference(for: slow, on: line, from: 0, to: 1, paths: &paths)?.lane, .local, label)
        }
    }

    /// The four-track line played for thirty-five minutes (both runs,
    /// start to end, as `QuadTrackLaneTests` plays them) with every answer
    /// checked (``GameWorld/AnswerAudit``): the trains' lanes are found
    /// from the index while the world advances, each one checked against
    /// going through every run, and the world ends as the one played
    /// without the checks.
    func testTheFourTrackLinePlayedWithEveryLaneCheckedEndsAsPlayedWithout() throws {
        func played(_ start: GameWorld) throws -> GameWorld {
            var world = start
            for _ in 0..<35 {
                try world.advance(ticks: 1)
                _ = world.deadlockedTrains()
            }
            return world
        }
        for walks in [false, true] {
            let start = try QuadTrackLaneTests.world(walks: walks)
            let (day, audit) = try AnswerAuditTests.audited { try played(start) }
            XCTAssertTrue(day == (try played(start)), "walks \(walks): the line played with every answer checked is not the line played without")
            XCTAssertGreaterThan(audit.lanesFromTheIndex, 0, "walks \(walks): no lane was ever found from the index")
            // Both runs ended at D, each on its own lane's track.
            XCTAssertEqual(QuadTrackLaneTests.edge(of: QuadTrackLaneTests.fast, in: day), QuadTrackLaneTests.edge(0, 8), "walks \(walks)")
            XCTAssertEqual(QuadTrackLaneTests.edge(of: QuadTrackLaneTests.slow, in: day), QuadTrackLaneTests.edge(1, 8), "walks \(walks)")
        }
    }
}
