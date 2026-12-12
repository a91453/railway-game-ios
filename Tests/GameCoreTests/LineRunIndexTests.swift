import Foundation
@testable import GameCore
import XCTest

/// Decision 1306 (GAMECORE-TICK-PERF): a line's runs are looked up in an
/// index (``LineRunIndex``) rather than gone through, a line's due runs are
/// kept for the second they were worked out at, and an idle step asks its
/// lines' runs of one memo. None of it changes an answer: here every
/// answer the new way is set beside the answer the old way (going through
/// every run, a memo for each train), minute by minute through a day of
/// 400 runs and over generated timetables at generated moments.
final class LineRunIndexTests: XCTestCase {
    static let main = LineID(rawValue: 1)
    static let weekdays = 0b011_1110
    static let weekend = 0b100_0001

    /// A run from stop `from` to stop `to` of the line A–B–C–D leaving at
    /// second `start`: five minutes a leg, the last of them a minute's
    /// call at each stop between.
    static func run(_ from: Int, _ to: Int, at start: Int64, days: Int = LineRun.everyDay) -> LineRun {
        let legs = abs(to - from)
        let times = (0...legs).map { leg -> LineRunTime in
            let time = start + Int64(leg) * 300
            return leg == 0 ? LineRunTime(arrival: time, departure: time) : LineRunTime(arrival: time - 60, departure: leg == legs ? time - 60 : time)
        }
        return LineRun(from: from, to: to, times: times, days: days)
    }

    /// 400 runs of the line A–B–C–D, in no order of time: every fourteen
    /// and a half minutes from 00:15 to past the next midnight, a run the
    /// length of the line each way, a short run from A leaving with the
    /// run the length of the line (two runs of one stop with one start),
    /// on weekdays only, and a short run from C, every third at weekends
    /// only.
    static var runs: [LineRun] {
        (0..<100).flatMap { round -> [LineRun] in
            let start = Int64(round) * 870 + 900
            return [
                run(3, 0, at: start + 420),
                run(0, 3, at: start),
                run(2, 3, at: start + 300, days: round % 3 == 0 ? weekend : LineRun.everyDay),
                run(0, 1, at: start, days: weekdays),
            ]
        }
    }

    /// A straight single track of thirteen columns: the depot West beside
    /// column 1, A, B, C and D beside columns 3, 5, 7 and 9, the depot
    /// East beside column 11; the line Main calling at A to D with `runs`
    /// and both depots, planned with a crawl (a column about a minute),
    /// under traffic control; a train in each depot and one at each end
    /// of the line.
    static func world(
        runs: [LineRun] = LineRunIndexTests.runs, trafficControl: Bool = true,
        trains: [(column: Int, facingEast: Bool)] = [(1, true), (11, false), (3, true), (9, false)]
    ) throws -> GameWorld {
        let track = TestLine(tiles: 13)
        var world = try GameWorld(
            bounds: WorldBounds(width: 14_336, height: 4_096), economy: fixtureEconomy(balance: 1_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        try track.build(in: &world)
        let west = try track.buildStation(named: "West", beside: 1, at: 0, in: &world)
        let stops = try [("A", 3), ("B", 5), ("C", 7), ("D", 9)].map { try track.buildStation(named: $0.0, beside: $0.1, at: 0, in: &world) }
        let east = try track.buildStation(named: "East", beside: 11, at: 0, in: &world)
        try world.setStationDepot(west, to: true)
        try world.setStationDepot(east, to: true)
        try world.createLine(named: "Main", stops: stops)
        try world.setLinePerformance(main, to: TrainPerformance(acceleration: 125, braking: 100, topSpeed: 1))
        try world.setLineRuns(main, to: runs)
        try world.setLineDepots(main, to: [west, east])
        try world.setTrafficControl(trafficControl)
        for (index, (x, facingEast)) in trains.enumerated() {
            let train = try world.purchaseTrain(named: "T\(index + 1)")
            try world.placeTrain(train.id, at: track.at(x, facingEast: facingEast))
            try world.setTrainMovementRate(train.id, to: 1_024)
            try world.assignTrain(train.id, to: main)
        }
        return world
    }

    /// 400 runs two trains keep up with most of: every forty-three and
    /// a half minutes a run the length of the line from A and, twenty
    /// minutes later, one back from D; between them short runs nothing is
    /// in place for (from B and from C, some at weekends only), which are
    /// dropped as they grow late.
    static var flowingRuns: [LineRun] {
        (0..<100).flatMap { round -> [LineRun] in
            let start = Int64(round) * 870 + 900
            guard round % 3 == 0 else {
                return [
                    run(1, 2, at: start + 120, days: round % 2 == 0 ? weekend : weekdays),
                    run(2, 1, at: start + 120, days: weekend),
                    run(2, 3, at: start + 300, days: round % 4 == 0 ? weekend : weekdays),
                    run(1, 0, at: start, days: weekend),
                ]
            }
            return [
                run(3, 0, at: start + 1_200),
                run(0, 3, at: start),
                run(2, 3, at: start + 300, days: weekend),
                run(1, 0, at: start, days: weekend),
            ]
        }
    }

    /// The same track and line with `flowingRuns` and two trains, one in
    /// each depot: they come out for the first runs and go up and down
    /// the line all day.
    static func flowingWorld() throws -> GameWorld {
        try world(runs: flowingRuns, trains: [(1, true), (11, false)])
    }

    private static func same(_ found: [(run: Int, day: Int64)], _ scanned: [(run: Int, day: Int64)]) -> Bool {
        found.count == scanned.count && zip(found, scanned).allSatisfy { $0.run == $1.run && $0.day == $1.day }
    }

    // MARK: - Whether a run fits a day

    /// Whether a run fits a day is what listing every call's last second
    /// finds, from the run and from its last second kept, for days from
    /// before the first to past the end of time; a run with no time fits
    /// none.
    func testWhetherARunFitsADayIsWhatListingEveryCallFinds() {
        let last = Int64.max / GameTime.secondsPerDay
        let days: [Int64] = [-3, -1, 0, 1, 6, 365, last - 3, last - 2, last - 1, last, last + 1, .max - 1, .max, .min]
        var all = Self.runs
        all.append(LineRun(from: 0, to: 1, times: []))
        all.append(Self.run(0, 3, at: LineRun.latestSecond - 1_000))
        var fitted = 0, refused = 0
        for run in all {
            for day in days {
                let listed = run.fitsListingEveryCall(onDay: day)
                XCTAssertEqual(run.fits(onDay: day), listed, "day \(day)")
                XCTAssertEqual(LineRun.fits(lastSecond: run.lastSecond, onDay: day), listed, "day \(day)")
                if listed { fitted += 1 } else { refused += 1 }
            }
        }
        XCTAssertEqual(LineRun(from: 0, to: 1, times: []).lastSecond, nil)
        XCTAssertEqual(Self.run(0, 3, at: 600).lastSecond, 1_440, "the last call arrives a minute before the third leg's five are up")
        XCTAssertGreaterThan(fitted, 0)
        XCTAssertGreaterThan(refused, 0)
    }

    // MARK: - The index

    /// The index lists the runs by first departure, then in their own
    /// order, and those of each first stop in their own order.
    func testTheIndexOrdersRunsByFirstDepartureAndByFirstStop() {
        let runs = Self.runs
        let index = LineRunIndex(runs)
        XCTAssertEqual(index.byDeparture.count, 400)
        XCTAssertEqual(index.byDeparture.sorted(), Array(0..<400))
        for (before, after) in zip(index.byDeparture, index.byDeparture.dropFirst()) {
            let earlier = runs[before].times[0].departure, later = runs[after].times[0].departure
            XCTAssertTrue(earlier < later || (earlier == later && before < after), "\(before) before \(after)")
        }
        XCTAssertEqual(index.departures, index.byDeparture.map { runs[$0].times[0].departure })
        XCTAssertEqual(index.byFirstStop.keys.sorted(), [0, 2, 3])
        for (stop, list) in index.byFirstStop {
            XCTAssertEqual(list, runs.indices.filter { runs[$0].from == stop }, "stop \(stop)")
        }
        // Halving: the first place at or after a second, and after it.
        XCTAssertEqual(index.firstPlace(departingFrom: .min), 0)
        XCTAssertEqual(index.firstPlace(departingAfter: .max), 400)
        XCTAssertEqual(index.firstPlace(departingFrom: 900), 0)
        XCTAssertEqual(index.firstPlace(departingAfter: 900), 2, "the two runs from A at 00:15")
        XCTAssertEqual(index.firstPlace(departingFrom: 901), 2)
        for second in stride(from: Int64(-600), through: 90_000, by: 137) {
            XCTAssertEqual(index.firstPlace(departingFrom: second), index.departures.firstIndex { $0 >= second } ?? 400, "\(second)")
            XCTAssertEqual(index.firstPlace(departingAfter: second), index.departures.firstIndex { $0 > second } ?? 400, "\(second)")
        }
        // A run with no time is in no list: it is never due.
        let odd = LineRunIndex(runs + [LineRun(from: 1, to: 2, times: [])])
        XCTAssertEqual(odd.byDeparture.count, 400)
        XCTAssertNil(odd.byFirstStop[1])
        XCTAssertEqual(odd.lastSeconds.count, 401)
    }

    // MARK: - A day, minute by minute

    /// Through 26 hours of `world`, a minute at a time (the hours the
    /// line sends runs in changed at 10:00 and taken off at 16:00), each
    /// answer from the index and from the memo is set beside the answer
    /// going through every run gives: the due runs now and at moments
    /// round now, the next second a run starts or stops being due, and
    /// the runs still to leave each stop. Returns how much was compared
    /// and how many runs sent a train out.
    private func compareADay(of start: GameWorld, _ name: String) throws -> (due: Int, changes: Int, pending: Int, sent: Int) {
        var world = start
        var memo = GameWorld.DirectionMemo()
        var due = 0, changes = 0, pending = 0
        var sent: Set<Int> = []
        for minute in 1...(26 * 60) {
            if minute == 600 { try world.setLineRunHours(Self.main, to: LineRunHours(first: 6 * 3_600, last: 22 * 3_600)) }
            if minute == 960 { try world.setLineRunHours(Self.main, to: nil) }
            try world.advance(ticks: 1)
            let line = try XCTUnwrap(world.line(id: Self.main))
            let now = world.clock.now
            let index = memo.paths.runIndex(of: line)
            XCTAssertTrue(index === memo.paths.runIndex(of: line), "\(name): the runs have not changed: the same index")
            for (place, day) in line.runDays.enumerated() where day != nil { sent.insert(place) }

            let scanned = line.dueRuns(at: now)
            XCTAssertTrue(Self.same(line.dueRuns(at: now, index: index), scanned), "\(name): due runs at minute \(minute)")
            // The memo: worked out, then given again.
            XCTAssertTrue(Self.same(world.dueRuns(of: line, memo: &memo), scanned), "\(name): due runs worked out into the memo at minute \(minute)")
            XCTAssertEqual(memo.dueRuns[Self.main]?.now, now)
            XCTAssertTrue(Self.same(world.dueRuns(of: line, memo: &memo), scanned), "\(name): due runs kept at minute \(minute)")
            due += scanned.count
            XCTAssertEqual(line.nextRunChange(after: now, index: index), line.nextRunChange(after: now), "\(name): next change at minute \(minute)")
            XCTAssertEqual(world.nextRunChange(of: line, after: now, paths: &memo.paths), line.nextRunChange(after: now))
            if line.nextRunChange(after: now) != nil { changes += 1 }
            // Moments round now: seconds within the minute, yesterday,
            // and days ahead, when other days' runs are looked at.
            for offset: Int64 in [-86_400, -1_801, -1, 17, 299, 300, 301, 1_800, 86_400, 3 * 86_400 + 41, 6 * 86_400] {
                let time = GameTime(seconds: now.seconds + offset)
                XCTAssertTrue(Self.same(line.dueRuns(at: time, index: index), line.dueRuns(at: time)), "\(name): due runs \(offset) s from minute \(minute)")
                XCTAssertEqual(line.nextRunChange(after: time, index: index), line.nextRunChange(after: time), "\(name): next change \(offset) s from minute \(minute)")
            }
            for station in line.stops + line.depots {
                let starts = world.pendingRunStarts(of: line, from: station)
                XCTAssertEqual(world.pendingRunStarts(of: line, from: station, paths: &memo.paths), starts, "\(name): runs still to leave \(station) at minute \(minute)")
                pending += starts.count
            }
        }
        return (due, changes, pending, sent.count)
    }

    /// Differential: a day of 400 runs four trains crowd a single track
    /// for (most runs wait, are held and are dropped for lateness), minute
    /// by minute: the index and the memo answer as going through every
    /// run.
    func testACrowdedDayOfFourHundredRunsAnswersFromTheIndexAsGoingThroughEveryRun() throws {
        let compared = try compareADay(of: Self.world(), "crowded")
        XCTAssertGreaterThan(compared.due, 1_000, "runs were due through the day")
        XCTAssertGreaterThan(compared.changes, 1_500)
        XCTAssertGreaterThan(compared.pending, 100_000)
        XCTAssertGreaterThan(compared.sent, 0)
    }

    /// Differential: a day of 400 runs two trains keep up with (out of
    /// the depots, up and down the line, the days their runs last ran
    /// changing all day), minute by minute: the index and the memo answer
    /// as going through every run.
    func testAFlowingDayOfFourHundredRunsAnswersFromTheIndexAsGoingThroughEveryRun() throws {
        let compared = try compareADay(of: Self.flowingWorld(), "flowing")
        XCTAssertGreaterThan(compared.due, 500, "runs were due through the day")
        XCTAssertGreaterThan(compared.changes, 1_500)
        XCTAssertGreaterThan(compared.pending, 50_000)
        XCTAssertGreaterThan(compared.sent, 40, "runs sent the trains out all day, so the days they last ran kept changing")
    }

    /// The flowing day in one call and a minute at a time ends in the
    /// same world: an idle stretch is skipped to the second the index
    /// finds as to the second going through every run found.
    func testAFlowingDayInOneCallIsTheDayMinuteByMinute() throws {
        var once = try Self.flowingWorld()
        var stepwise = once
        try once.advance(ticks: 26 * 60)
        for _ in 0..<(26 * 60) { try stepwise.advance(ticks: 1) }
        XCTAssertTrue(once == stepwise, "one long step and a minute at a time differ")
        XCTAssertGreaterThan(once.line(id: Self.main)?.runDays.count { $0 != nil } ?? 0, 40)
    }

    // MARK: - Generated timetables

    /// Differential over generated timetables at generated moments: runs
    /// of generated ends, times, days of the week and ways round a ring,
    /// some with the same start, the days they last ran and the hours
    /// they are sent in generated too, asked at moments from before the
    /// first day to days ahead: the due runs, the next change and the
    /// runs still to leave each stop from the index are those going
    /// through every run finds.
    func testGeneratedTimetablesAnswerFromTheIndexAsGoingThroughEveryRun() throws {
        var due = 0, changes = 0, pending = 0
        let ran = try runCampaign("runs.index", cases: 30) { testCase in
            var world = try Self.world(runs: [Self.run(0, 3, at: 600)], trafficControl: false)
            let count = 1 + testCase.random.below(120)
            let spread = [Int64(600), 7_200, 86_400, LineRun.latestSecond - 2_000][testCase.random.below(4)]
            let runs = (0..<count).map { _ -> LineRun in
                var from = testCase.random.below(4), to = testCase.random.below(4)
                if from == to { to = (from + 1) % 4; if testCase.random.below(2) == 0 { swap(&from, &to) } }
                // Starts on a coarse grid, so that some fall together.
                let start = Int64(testCase.random.below(Int(spread / 60) + 1)) * 60
                let days = testCase.random.below(4) == 0 ? 1 + testCase.random.below(LineRun.everyDay) : LineRun.everyDay
                return Self.run(from, to, at: start, days: days)
            }
            try world.setLineRuns(Self.main, to: runs)
            var line = try XCTUnwrap(world.line(id: Self.main))
            let day = Int64(testCase.random.below(9))
            line.runDays = runs.map { _ in testCase.random.below(3) == 0 ? nil : max(0, day - 2 + Int64(testCase.random.below(4))) }
            if testCase.random.below(3) == 0 {
                let first = Int64(testCase.random.below(Int(spread)))
                line.runHours = LineRunHours(first: first, last: first + Int64(testCase.random.below(Int(spread))))
            }
            testCase.note("\(count) runs over \(spread) s, day \(day), hours \(String(describing: line.runHours))")
            let index = LineRunIndex(line.runs)
            var paths = GameWorld.PathMemo()
            for _ in 0..<40 {
                let second = day * GameTime.secondsPerDay + Int64(testCase.random.below(Int(3 * GameTime.secondsPerDay))) - GameTime.secondsPerDay
                    - (testCase.random.below(10) == 0 ? 20 * GameTime.secondsPerDay : 0)
                let now = GameTime(seconds: second)
                let scanned = line.dueRuns(at: now)
                testCase.expect(Self.same(line.dueRuns(at: now, index: index), scanned), "due runs at \(second)")
                testCase.expect(line.nextRunChange(after: now, index: index) == line.nextRunChange(after: now), "next change after \(second)")
                due += scanned.count
                if line.nextRunChange(after: now) != nil { changes += 1 }
                // The world's clock is asked through a copy moved there.
                var moved = world
                moved.clock = GameClock(now: now, speed: .normal)
                for station in line.stops {
                    let starts = moved.pendingRunStarts(of: line, from: station)
                    testCase.expect(moved.pendingRunStarts(of: line, from: station, paths: &paths) == starts, "runs still to leave \(station) at \(second)")
                    pending += starts.count
                }
            }
        }
        assertVolume(ran == 30 * PropertySeeds.active.count, "every case ran")
        assertVolume(due > 300 && changes > 2_000 && pending > 20_000, "the cases asked little: \(due) due, \(changes) changes, \(pending) still to leave")
    }

    /// Near the end of time, where a run's day no longer fits a clock, the
    /// index finds what going through every run finds, never an overflow.
    func testTheIndexNearTheEndOfTime() throws {
        let world = try Self.world(trafficControl: false)
        let line = try XCTUnwrap(world.line(id: Self.main))
        let index = LineRunIndex(line.runs)
        var paths = GameWorld.PathMemo()
        for back: Int64 in [0, 1, 100, 1_800, 3_000, 86_399, 86_400, 100_000, 172_800, 200_000, 400_000, 900_000] {
            let now = GameTime(seconds: Int64.max - back)
            XCTAssertTrue(Self.same(line.dueRuns(at: now, index: index), line.dueRuns(at: now)), "\(back) s before the end")
            XCTAssertEqual(line.nextRunChange(after: now, index: index), line.nextRunChange(after: now), "\(back) s before the end")
            var late = world
            late.clock = GameClock(now: now, speed: .normal)
            for station in line.stops {
                XCTAssertEqual(late.pendingRunStarts(of: line, from: station, paths: &paths), late.pendingRunStarts(of: line, from: station), "\(back) s before the end")
            }
        }
    }

    // MARK: - An idle step's questions

    /// Differential: at every minute of the day of 400 runs, whether a run
    /// of the line has a train ready, whether one waits only for its
    /// route and when a held run starts, asked of one memo kept for the
    /// whole look (as an idle step now asks), is what asking each with a
    /// memo for every train (as it asked before) says.
    func testOneMemoForAnIdleStepsQuestionsAnswersAsAMemoEach() throws {
        var world = try Self.world()
        var ready = 0, waiting = 0, held = 0
        for minute in 1...(26 * 60) {
            try world.advance(ticks: 1)
            let line = try XCTUnwrap(world.line(id: Self.main))
            var asked = GameWorld.DirectionMemo()
            let isReady = world.hasReadyRun(line, memo: &asked)
            XCTAssertEqual(isReady, world.hasReadyRun(line), "a run with a train ready at minute \(minute)")
            let start = world.heldRunStart(of: line, memo: &asked)
            XCTAssertEqual(start, world.heldRunStart(of: line), "a held run's start at minute \(minute)")
            let waits = world.hasRunWaitingForRoute(line, memo: &asked)
            XCTAssertEqual(waits, world.hasRunWaitingForRoute(line), "a run waiting for its route at minute \(minute)")
            if isReady { ready += 1 }
            if waits { waiting += 1 }
            if start != nil { held += 1 }
        }
        XCTAssertGreaterThan(waiting + held, 0, "no run ever waited for its route, so little was compared")
        _ = ready
    }
}
