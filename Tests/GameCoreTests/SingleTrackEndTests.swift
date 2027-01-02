@testable import GameCore
import XCTest

/// Decision 1911: what the dispatcher does where a double line ends in a
/// long stretch of single track, and at a terminal with more than one track.
///
///       ┌─── 18 km ────┐    ┌─ S1 ─┐                       ┌─ E1
///   W ──┤              ├────┤      ├──── 16 km, M halfway ─┤
///   │   └──────────────┘    └─ S2 ─┘                       └─ E2
///   D
///
/// The line calls at W, S, (M) and E. `ends` is how many tracks E has,
/// `loop` whether M is a stop with a second track, and `double` lays the
/// 16 km with two tracks. The depot D is on W's side.
final class SingleTrackEndTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let w: StationID, s: StationID, e: StationID, depot: StationID
        let line: LineID
        let trackW: TrackEdgeID, tracksS: [TrackEdgeID], tracksE: [TrackEdgeID]
        /// E's place in the line's stops.
        let end: Int

        /// A train of the line standing with its head at `offset` on `edge`,
        /// pointing out from W, or back to it.
        mutating func stand(_ name: String, on edge: TrackEdgeID, offset: Int64 = 10_240, back: Bool = false) throws -> TrainID {
            // A place on an edge is measured the way the train points.
            let offset = back ? try XCTUnwrap(world.trackEdge(edge)?.length) - offset : offset
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: back ? .backward : .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 1_536)
            try world.assignTrain(id, to: line)
            return id
        }

        /// `train`, where it stands, as it would set off on run `run`.
        func leaving(_ train: TrainID, on run: Int) throws -> Train {
            var memo = GameWorld.DirectionMemo()
            let line = try XCTUnwrap(world.lines.first { $0.id == self.line })
            let standing = try XCTUnwrap(world.train(id: train))
            let trip = try XCTUnwrap(world.runTrip(of: line, line.runs[run], for: standing, memo: &memo), "the run's way")
            let timetable = trip.timetable(line.runs[run], calling: line.stops, day: 0, sentOutAt: world.clock.now)
            return try XCTUnwrap(world.sentOut(standing, on: timetable, paths: &memo.paths))
        }

        func filling(_ train: Train) -> TrainID? {
            var memo = GameWorld.DirectionMemo()
            return world.trainFillingTheEnd(of: train, along: world.routeStretches(of: train).stretches, memo: &memo)
        }
    }

    private func at(_ minute: Int64) -> LineRunTime {
        LineRunTime(arrival: minute * 60, departure: minute * 60)
    }

    private func makeScene(ends: Int, loop: Bool = false, double: Bool = false, blockSections: Bool = true, runs: (Int) -> [LineRun]) throws -> Scene {
        let y: Int64 = 32_768
        var world = try GameWorld(
            bounds: WorldBounds(width: 2_700_000, height: 65_536), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        func node(_ x: Int64, _ up: Int64 = 0) throws -> TrackNodeID { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y + up)) }
        /// From `from` at `x` to `to` at `end`, a second track beside the straight one.
        func beside(_ from: TrackNodeID, _ x: Int64, _ to: TrackNodeID, _ end: Int64) throws -> TrackEdgeID {
            let one = try node(x + 40_960, 2_048), two = try node(end - 40_960, 2_048)
            try world.buildTrackEdge(from: from, to: one)
            let middle = try world.buildTrackEdge(from: one, to: two)
            try world.buildTrackEdge(from: two, to: to)
            return middle
        }
        func platform(_ station: StationID, _ edge: TrackEdgeID, from: Int64 = 2_048) throws {
            try world.addTrackPlatform(station, on: edge, from: from, to: from + 8_192)
        }
        func station(_ name: String, _ x: Int64) throws -> StationID {
            try world.buildStation(named: name, at: PlanPoint(x: x, y: y + 12_288)).id
        }
        let first = try node(65_536), a = try node(98_304), b = try node(1_275_840), c = try node(1_300_416), d = try node(1_423_296), e = try node(2_447_296)
        let trackW = try world.buildTrackEdge(from: first, to: a)
        try world.buildTrackEdge(from: a, to: b)
        _ = try beside(a, 98_304, b, 1_275_840)
        try world.buildTrackEdge(from: b, to: c)
        let s1 = try world.buildTrackEdge(from: c, to: d)
        let s2 = try beside(c, 1_300_416, d, 1_423_296)
        let w = try station("W", 73_728), s = try station("S", 1_360_000)
        try platform(w, trackW)
        try platform(s, s1, from: 45_056)
        try platform(s, s2, from: 2_048)
        var stops = [w, s]
        if loop {
            let m1 = try node(1_900_000), m2 = try node(2_022_880)
            try world.buildTrackEdge(from: d, to: m1)
            let main = try world.buildTrackEdge(from: m1, to: m2)
            let side = try beside(m1, 1_900_000, m2, 2_022_880)
            try world.buildTrackEdge(from: m2, to: e)
            let m = try station("M", 1_950_000)
            try platform(m, main, from: 45_056)
            try platform(m, side, from: 2_048)
            stops.append(m)
        } else {
            try world.buildTrackEdge(from: d, to: e)
            if double { _ = try beside(d, 1_423_296, e, 2_447_296) }
        }
        var tracksE: [TrackEdgeID] = []
        let eStation = try station("E", 2_490_000)
        for track in 0..<ends {
            let edge = try world.buildTrackEdge(from: e, to: node(2_500_000, Int64(track) * 2_048))
            try platform(eStation, edge, from: 40_960)
            tracksE.append(edge)
        }
        stops.append(eStation)
        // The depot, one siding for one train, on W's far side.
        let siding = try world.buildTrackEdge(from: node(1_024), to: first)
        let depot = try station("D", 6_144)
        try world.addTrackPlatform(depot, on: siding, from: 2_048, to: 4_096)
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "Main", stops: stops).id
        try world.setLineRuns(line, to: runs(stops.count - 1))
        try world.setTrafficControl(true)
        world.setBlockSections(blockSections)
        return Scene(world: world, w: w, s: s, e: eStation, depot: depot, line: line, trackW: trackW, tracksS: [s1, s2], tracksE: tracksE, end: stops.count - 1)
    }

    // MARK: - The full end

    /// A run from S to E at 10:00, and one from E back to S at `back`.
    private func shuttle(_ end: Int, back: Int64 = 620) -> [LineRun] {
        func times(_ start: Int64) -> [LineRunTime] { (0...(end - 1)).map { at(start + Int64($0) * 20) } }
        return [LineRun(from: 1, to: end, times: times(600)), LineRun(from: end, to: 1, times: times(back))]
    }

    /// E's one track is taken: the train for E waits at S, where E's train
    /// can pass it, until that one is off E's track, then runs. Once E's
    /// train is on its way neither is deadlocked.
    func testATrainWaitsBeforeTheSingleTrackToAFullEnd() throws {
        var scene = try makeScene(ends: 1) { self.shuttle($0, back: 604) }
        // On the track Home does not take.
        let out = try scene.stand("Out", on: scene.tracksS[1])
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        XCTAssertEqual(scene.filling(try scene.leaving(out, on: 0)), home)

        var left: Int64?, freed: Int64?, arrived: Int64?, backAtS: Int64?
        for _ in 595..<670 {
            try scene.world.advance(ticks: 1)
            let now = scene.world.clock.now.minute
            if freed != nil { XCTAssertEqual(scene.world.deadlockedTrains(), [], "at \(now)") }
            if left == nil, !scene.world.stationsStoppedAt(by: out).contains(scene.s) { left = now }
            if freed == nil, !scene.world.stationsStoppedAt(by: home).contains(scene.e) { freed = now }
            if backAtS == nil, scene.world.stationsStoppedAt(by: home).contains(scene.s) { backAtS = now }
            if arrived == nil, scene.world.stationsStoppedAt(by: out).contains(scene.e) { arrived = now }
        }
        XCTAssertGreaterThan(try XCTUnwrap(left, "Out left S"), try XCTUnwrap(freed, "Home left E"))
        // It goes as soon as Home is off the single track.
        XCTAssertLessThanOrEqual(try XCTUnwrap(left), try XCTUnwrap(backAtS, "Home reached S") + 1)
        XCTAssertNotNil(arrived, "Out reached E")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// The end is full only while a train is on its track, or bound for it.
    func testTheEndIsFreeAsSoonAsItsTrainHasLeft() throws {
        var scene = try makeScene(ends: 1) { self.shuttle($0) }
        let out = try scene.stand("Out", on: scene.tracksS[0], offset: 53_248)
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        let leaving = try scene.leaving(out, on: 0)
        XCTAssertEqual(scene.filling(leaving), home)
        try scene.world.unassignTrain(home)
        XCTAssertEqual(scene.filling(leaving), home, "whoever's train it is")
        try scene.world.unplaceTrain(home)
        XCTAssertNil(scene.filling(leaving))
    }

    /// With a track free at the end the train goes; with that one spoken
    /// for by a train on its way there, it waits.
    func testATrainOnItsWayTakesOneOfTheEndsTracks() throws {
        var scene = try makeScene(ends: 2) { self.shuttle($0) }
        let out = try scene.stand("Out", on: scene.tracksS[0], offset: 53_248)
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        let leaving = try scene.leaving(out, on: 0)
        XCTAssertNil(scene.filling(leaving))
        let ahead = try scene.stand("Ahead", on: scene.tracksS[1])
        let place = try XCTUnwrap(scene.world.trains.firstIndex { $0.id == ahead })
        let bound = try scene.leaving(ahead, on: 0)
        scene.world.trains[place].execution = bound.execution
        scene.world.trains[place].movement = bound.movement
        scene.world.trains[place].timetable = bound.timetable
        XCTAssertEqual(scene.filling(leaving), home)
    }

    /// Decision 2565: a train for the end that stands aside no nearer it goes
    /// after the one that asks, so it takes none of the end's tracks.
    func testATrainStandingAsideTakesNoneOfTheEndsTracks() throws {
        var scene = try makeScene(ends: 2) { self.shuttle($0) }
        let out = try scene.stand("Out", on: scene.tracksS[0], offset: 53_248)
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        let leaving = try scene.leaving(out, on: 0)
        let aside = try scene.stand("Aside", on: scene.tracksS[1])
        let place = try XCTUnwrap(scene.world.trains.firstIndex { $0.id == aside })
        let bound = try scene.leaving(aside, on: 0)
        scene.world.trains[place].execution = bound.execution
        scene.world.trains[place].timetable = bound.timetable
        XCTAssertTrue(scene.world.trains[place].movement.edges.isEmpty)
        XCTAssertNil(scene.filling(leaving), "E's other track is free for it")
        // On its way, it has taken that track.
        scene.world.trains[place].movement = bound.movement
        XCTAssertEqual(scene.filling(leaving), home)
    }

    /// A loop to wait at on the way counts as one more place, for one train.
    func testALoopOnTheWayIsAPlaceToWait() throws {
        var scene = try makeScene(ends: 1, loop: true) { self.shuttle($0) }
        let out = try scene.stand("Out", on: scene.tracksS[0], offset: 53_248)
        _ = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        XCTAssertNil(scene.filling(try scene.leaving(out, on: 0)))
    }

    /// Not on double track, not for an empty run, and not without block
    /// sections, where a train takes its whole way or none.
    func testOnlyAServiceOverSingleTrackWithBlockSectionsWaits() throws {
        var double = try makeScene(ends: 1, double: true) { self.shuttle($0) }
        let one = try double.stand("Out", on: double.tracksS[0], offset: 53_248)
        _ = try double.stand("Home", on: double.tracksE[0], offset: 40_960, back: true)
        XCTAssertNil(double.filling(try double.leaving(one, on: 0)))

        var scene = try makeScene(ends: 1) { self.shuttle($0) }
        let out = try scene.stand("Out", on: scene.tracksS[0], offset: 53_248)
        _ = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        var empty = try scene.leaving(out, on: 0)
        empty.isDeadheading = true
        XCTAssertNil(scene.filling(empty))
        scene.world.setBlockSections(false)
        XCTAssertNil(scene.filling(try scene.leaving(out, on: 0)))
    }

    // MARK: - Another track of the terminal

    /// Two trains from S to E, five minutes apart, over double track: the
    /// second follows the first and stands on E's other track. Before, it
    /// waited at S until the first was in.
    func testASecondTrainFollowsToTheTerminalsOtherTrack() throws {
        for blockSections in [true, false] {
            var scene = try makeScene(ends: 2, double: true, blockSections: blockSections) { end in
                [600, 605].map { LineRun(from: 1, to: end, times: [self.at($0), self.at($0 + 25)]) }
            }
            let first = try scene.stand("First", on: scene.tracksS[0], offset: 53_248)
            let second = try scene.stand("Second", on: scene.tracksS[1])
            var left: Int64?, firstIn: Int64?, secondIn: Int64?
            for _ in 595..<650 {
                try scene.world.advance(ticks: 1)
                let now = scene.world.clock.now.minute
                XCTAssertEqual(scene.world.deadlockedTrains(), [], "at \(now)")
                if left == nil, !scene.world.stationsStoppedAt(by: second).contains(scene.s) { left = now }
                if firstIn == nil, scene.world.stationsStoppedAt(by: first).contains(scene.e) { firstIn = now }
                if secondIn == nil, scene.world.stationsStoppedAt(by: second).contains(scene.e) { secondIn = now }
            }
            XCTAssertLessThanOrEqual(try XCTUnwrap(left, "Second left S"), 607, "block sections \(blockSections)")
            XCTAssertLessThan(try XCTUnwrap(left), try XCTUnwrap(firstIn, "First reached E"))
            XCTAssertNotNil(secondIn, "Second reached E, block sections \(blockSections)")
            XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
        }
    }

    /// With one track at the terminal there is no other to go to: the
    /// second waits.
    func testWithOneTrackAtTheTerminalTheSecondWaits() throws {
        var scene = try makeScene(ends: 1, double: true, blockSections: false) { end in
            [600, 605].map { LineRun(from: 1, to: end, times: [self.at($0), self.at($0 + 25)]) }
        }
        let first = try scene.stand("First", on: scene.tracksS[0], offset: 53_248)
        let second = try scene.stand("Second", on: scene.tracksS[1])
        for _ in 595..<615 { try scene.world.advance(ticks: 1) }
        XCTAssertFalse(scene.world.stationsStoppedAt(by: first).contains(scene.s))
        XCTAssertTrue(scene.world.stationsStoppedAt(by: second).contains(scene.s))
    }

    // MARK: - The empty run

    /// `train`, at E, as it would set off empty for the depot.
    private func emptyRun(_ scene: Scene, _ train: TrainID) throws -> (leaving: Train, line: ServiceLine) {
        var memo = GameWorld.DispatchMemo()
        let index = try XCTUnwrap(scene.world.trains.firstIndex { $0.id == train })
        let entry = try XCTUnwrap(scene.world.runDepotEntry(of: scene.world.lines[0], index: index, memo: &memo))
        return (try XCTUnwrap(entry.leaving), scene.world.lines[0])
    }

    /// Without block sections an empty run into the depot waits for a run
    /// that starts at S for E before it would be through, and for none that
    /// starts after.
    func testAnEmptyRunWaitsForARunComingAtIt() throws {
        for (start, waits) in [(Int64(585), false), (586, true), (614, true), (615, false)] {
            var scene = try makeScene(ends: 2, blockSections: false) { end in
                [LineRun(from: 1, to: end, times: [self.at(start), self.at(start + 25)])]
            }
            try scene.world.setLineDepots(scene.line, to: [scene.depot])
            let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
            let (leaving, line) = try emptyRun(scene, home)
            var memo = GameWorld.DirectionMemo()
            XCTAssertEqual(scene.world.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo), waits, "a run at \(start)")
            XCTAssertFalse(scene.world.emptyRunWaits(leaving, of: line, lead: GameWorld.farDepotLead - 1, memo: &memo), "a near depot")
            scene.world.setBlockSections(true)
            XCTAssertFalse(scene.world.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo), "with block sections")
        }
    }

    /// Decision 2183: a run of the day before yesterday may be timed to
    /// leave just before the second midnight, so it is still due just after.
    func testAnEmptyRunWaitsForARunOfTheDayBeforeYesterday() throws {
        // On one weekday only: that of day 0, two days before, or of day 1.
        func only(_ day: Int64) throws -> Int {
            try XCTUnwrap((0..<7).map { 1 << $0 }.first { LineRun(from: 1, to: 2, times: [at(0), at(1)], days: $0).runs(onDay: day) })
        }
        for (days, waits) in [(try only(0), true), (try only(1), false)] {
            var scene = try makeScene(ends: 2, blockSections: false) { end in
                [LineRun(from: 1, to: end, times: [self.at(2_878), self.at(2_879)], days: days)]
            }
            try scene.world.setLineDepots(scene.line, to: [scene.depot])
            let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
            let (leaving, line) = try emptyRun(scene, home)
            scene.world.clock = GameClock(now: GameTime(minutes: 2 * 1_440 + 2), speed: .normal)
            var memo = GameWorld.DirectionMemo()
            XCTAssertEqual(scene.world.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo), waits, "on days \(days)")
        }
    }

    /// Decision 2360: the look back to the day before yesterday is the simple
    /// rules' alone: with block sections, or with traffic control off, the
    /// same run keeps nothing waiting. The look goes ahead over midnight too.
    func testTheDaysLookedAtAreTheSimpleRulesAlone() throws {
        // (the run's minute of its day, the minute it is now)
        for (start, now) in [(Int64(2_878), Int64(2 * 1_440 + 2)), (5, 2 * 1_440 + 1_438)] {
            var scene = try makeScene(ends: 2, blockSections: false) { end in
                [LineRun(from: 1, to: end, times: [self.at(start), self.at(start + 1)])]
            }
            try scene.world.setLineDepots(scene.line, to: [scene.depot])
            let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
            let (leaving, line) = try emptyRun(scene, home)
            scene.world.clock = GameClock(now: GameTime(minutes: now), speed: .normal)
            var memo = GameWorld.DirectionMemo()
            XCTAssertTrue(scene.world.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo), "a run at \(start), at \(now)")
            var blocks = scene.world
            blocks.setBlockSections(true)
            XCTAssertFalse(blocks.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo), "with block sections, a run at \(start)")
            var free = scene.world
            try free.setTrafficControl(false)
            XCTAssertFalse(free.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo), "without traffic control, a run at \(start)")
        }
    }

    /// Decision 2183: where another station's platform meets the line's, the
    /// train stands at both, and the one its line calls at counts, though the
    /// other has the lower number.
    func testAnEmptyRunWaitsWhereAnotherStationsPlatformMeetsItsOwn() throws {
        var scene = try makeScene(ends: 2, blockSections: false) { end in
            [LineRun(from: 1, to: end, times: [self.at(600), self.at(625)])]
        }
        try scene.world.setLineDepots(scene.line, to: [scene.depot])
        // The head stands where E's platform begins and the other's ends.
        let other = try scene.world.buildStation(named: "X", at: PlanPoint(x: 2_488_000, y: 45_056)).id
        try scene.world.addTrackPlatform(other, on: scene.tracksE[0], from: 38_912, to: 40_960)
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        let (leaving, line) = try emptyRun(scene, home)
        XCTAssertLessThan(scene.e, other)
        XCTAssertEqual(scene.world.stationsStoppedAt(by: home), [scene.e, other])
        var memo = GameWorld.DirectionMemo()
        XCTAssertTrue(scene.world.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo))
        var renamed = line
        renamed.stops[scene.end] = other
        XCTAssertTrue(scene.world.emptyRunWaits(leaving, of: renamed, lead: 20, memo: &memo), "the line calls at the second station")
        renamed.stops[scene.end] = scene.depot
        XCTAssertFalse(scene.world.emptyRunWaits(leaving, of: renamed, lead: 20, memo: &memo), "the line calls at neither")
    }

    /// Decision 2183: near the end of time the seconds a run is due in stop
    /// at the last an `Int64` holds, where the sum stopped the program.
    func testAnEmptyRunIsWeighedAtTheEndOfTime() throws {
        var scene = try makeScene(ends: 2, blockSections: false) { end in
            [LineRun(from: 1, to: end, times: [self.at(600), self.at(625)])]
        }
        try scene.world.setLineDepots(scene.line, to: [scene.depot])
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        let (leaving, line) = try emptyRun(scene, home)
        var memo = GameWorld.DirectionMemo()
        for margin: Int64 in [0, 10, 1_199, 1_200] {
            scene.world.clock = GameClock(now: GameTime(seconds: .max - margin), speed: .normal)
            XCTAssertFalse(scene.world.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo), "no run fits so late")
        }
        XCTAssertFalse(scene.world.emptyRunWaits(leaving, of: line, lead: .max, memo: &memo))
        scene.world.clock = GameClock(now: GameTime(minutes: 595), speed: .normal)
        XCTAssertTrue(scene.world.emptyRunWaits(leaving, of: line, lead: .max, memo: &memo), "however far the depot")
    }

    /// Nor on double track, where the two pass.
    func testAnEmptyRunOverDoubleTrackDoesNotWait() throws {
        var scene = try makeScene(ends: 2, double: true, blockSections: false) { end in
            [LineRun(from: 1, to: end, times: [self.at(600), self.at(625)])]
        }
        try scene.world.setLineDepots(scene.line, to: [scene.depot])
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        let (leaving, line) = try emptyRun(scene, home)
        var memo = GameWorld.DirectionMemo()
        XCTAssertFalse(scene.world.emptyRunWaits(leaving, of: line, lead: 20, memo: &memo))
    }

    // MARK: - A full depot

    /// A train between runs in the way of a deadlock goes to the line's
    /// other end only when no depot of the line has a siding for it.
    func testWithTheDepotFullATrainInTheWayGoesToTheOtherEnd() throws {
        var scene = try makeScene(ends: 1, blockSections: false) { self.shuttle($0, back: 1_200) }
        try scene.world.setLineDepots(scene.line, to: [scene.depot])
        let out = try scene.stand("Out", on: scene.tracksS[1])
        let home = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
        let stuck = [out: (candidate: try scene.leaving(out, on: 0), departs: true)]
        var memo = GameWorld.DispatchMemo()
        XCTAssertNil(scene.world.runTrainToAnotherEnd(in: stuck, memo: &memo), "the depot has room")

        let siding = try XCTUnwrap(scene.world.network.platforms(of: scene.depot).first?.edge)
        _ = try scene.stand("In", on: siding, offset: 4_096)
        var again = GameWorld.DispatchMemo()
        let sent = try XCTUnwrap(scene.world.runTrainToAnotherEnd(in: stuck, memo: &again))
        XCTAssertEqual(scene.world.trains[sent.index].id, home)
        XCTAssertEqual(sent.trip.deadhead.map { _ in true }, true)
    }

    // MARK: - Many minutes at once

    func testABatchEndsWhereMinutesDo() throws {
        for (ends, double, blockSections) in [(1, false, true), (2, true, true), (2, true, false), (2, false, false)] {
            var scene = try makeScene(ends: ends, double: double, blockSections: blockSections) { self.shuttle($0) }
            _ = try scene.stand("Out", on: scene.tracksS[0], offset: 53_248)
            _ = try scene.stand("Home", on: scene.tracksE[0], offset: 40_960, back: true)
            var minutes = scene.world, batched = scene.world
            for _ in 0..<75 { try minutes.advance(ticks: 1) }
            try GameWorld.$answerAudit.withValue(GameWorld.AnswerAudit()) { try batched.advance(ticks: 75) }
            XCTAssertEqual(batched, minutes, "\(ends) tracks, double \(double), block sections \(blockSections)")
        }
    }
}
