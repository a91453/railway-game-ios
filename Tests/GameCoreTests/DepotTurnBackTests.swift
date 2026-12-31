import Foundation
@testable import GameCore
import XCTest

/// Decision 1994 (P1-E1): a depot laid as many real ones are, whose lead
/// runs in on a headshunt and whose other sidings leave that track
/// backwards. A train runs in on the headshunt, turns round and is put away
/// on a siding inside, and comes forward to the headshunt again before it
/// leaves (``GameWorld/depotYard(_:length:paths:)``).
///
///   H1 ══╗                      ┌──── (B) ─────────────── (C)
///   H2 ══╩═ S0 ─ S1 ─── lead ───┘
///                  └─ S2 ─┬═ Q1
///                         └═ Q2
///
/// From the lead a train comes to H1 and H2 alone; Q1 and Q2 are reached
/// from them, turned round.
final class DepotTurnBackTests: XCTestCase {
    private struct Yard {
        var world: GameWorld
        let line: LineID
        let b: StationID
        let c: StationID
        let depot: StationID
        /// The headshunts' edges, then the inside sidings'.
        let headshunts: [TrackEdgeID]
        let inside: [TrackEdgeID]
        var trains: [TrainID] = []

        /// The edge of the depot train `id` stands on, or `nil`.
        func siding(of id: TrainID) -> TrackEdgeID? {
            guard let train = world.train(id: id), world.isStopped(train, at: depot), case .onEdge(let traversal, _)? = train.position else { return nil }
            return traversal.edge
        }
    }

    /// The world at 10:00: a line from B to C with `runs`, its depot with
    /// one or two headshunts and `inside` sidings behind them, each for
    /// `slots` of its trains of two cars.
    private func makeYard(headshunts: Int = 1, inside: Int = 2, slots: Int64 = 1, plain: Bool = false, runs: [LineRun], blockSections: Bool = true, control: Bool = true) throws -> Yard {
        var world = try GameWorld(
            bounds: WorldBounds(width: 278_528, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
        )
        func node(_ x: Int64, _ y: Int64) throws -> TrackNodeID { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        func edge(_ from: TrackNodeID, _ to: TrackNodeID) throws -> TrackEdgeID { try world.buildTrackEdge(from: from, to: to) }
        // Every turnout within 1 in 16 of straight on (see `TrackNodeEnd`).
        let s0 = try node(33_792, 8_192), s1 = try node(41_984, 8_192), gate = try node(74_752, 8_192)
        var turning = [try edge(node(17_408, 8_192), s0)]
        if headshunts == 2 { turning.append(try edge(node(17_408, 9_216), s0)) }
        _ = try edge(s0, s1)
        _ = try edge(s1, gate)
        // The sidings inside leave the headshunts' track eastward; plain,
        // westward beside the headshunts, straight off the lead.
        let s2 = try node(plain ? 25_600 : 58_368, 7_168)
        _ = try edge(s1, s2)
        var sidings = [try edge(s2, node(plain ? 9_216 : 74_752, 6_144))]
        if inside > 1 { sidings.append(try edge(s2, node(plain ? 9_216 : 74_752, 5_120))) }
        /// Two tracks from `from` to a node `length` further east, the
        /// second beside the first; the edges trains may stand on.
        func pair(from: TrackNodeID, _ x: Int64, length: Int64, joined: Bool = true) throws -> (tracks: [TrackEdgeID], end: TrackNodeID) {
            let end = try node(x + length, 8_192)
            let straight = try edge(from, end), near = try node(x + 16_384, 9_216)
            _ = try edge(from, near)
            guard joined else { return ([straight, try edge(near, node(x + length, 9_216))], end) }
            let beside = try node(x + length - 16_384, 9_216)
            let side = try edge(near, beside)
            _ = try edge(beside, end)
            return ([straight, side], end)
        }
        let (platforms, east) = try pair(from: gate, 74_752, length: 49_152)
        let open = try node(132_096, 8_192)
        _ = try edge(east, open)
        let (_, close) = try pair(from: open, 132_096, length: 98_304)
        let mouth = try node(238_592, 8_192)
        _ = try edge(close, mouth)
        let (far, _) = try pair(from: mouth, 238_592, length: 32_768, joined: false)
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 100_000, y: 10_240)).id
        try world.addTrackPlatform(b, on: platforms[0], from: 20_480, to: 28_672)
        try world.addTrackPlatform(b, on: platforms[1], from: 4_096, to: 12_288)
        let c = try world.buildStation(named: "C", at: PlanPoint(x: 262_000, y: 10_240)).id
        try world.addTrackPlatform(c, on: far[0], from: 20_480, to: 28_672)
        try world.addTrackPlatform(c, on: far[1], from: 4_096, to: 12_288)
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 50_000, y: 2_048)).id
        let room = 1_024 + (slots - 1) * (1_024 + GameWorld.tandemGap)
        for siding in turning + sidings {
            // By the buffer stop: clear of the next siding at the turnout.
            let length = try XCTUnwrap(world.trackEdge(siding)?.length), west = turning.contains(siding)
            try world.addTrackPlatform(depot, on: siding, from: west ? 1_024 : length - 1_024 - room, to: west ? 1_024 + room : length - 1_024)
        }
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "L", stops: [b, c]).id
        try world.setLineRuns(line, to: runs)
        try world.setLineDepots(line, to: [depot])
        world.setKeepLeft(true)
        try world.setTrafficControl(control)
        world.setBlockSections(blockSections)
        return Yard(world: world, line: line, b: b, c: c, depot: depot, headshunts: turning, inside: sidings)
    }

    /// A train of two cars of `line` (the yard's when `nil`), standing at
    /// `offset` along `edge`, facing on along it or `backward`.
    @discardableResult
    private func stand(_ name: String, in yard: inout Yard, on edge: TrackEdgeID, offset: Int64, backward: Bool = false, line: LineID? = nil) throws -> TrainID {
        let id = try yard.world.purchaseTrain(named: name).id
        try yard.world.setTrainCars(id, to: 2)
        let control = yard.world.isTrafficControlEnabled
        try yard.world.setTrafficControl(false)
        try yard.world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: backward ? .backward : .forward), offset: offset))
        try yard.world.setTrainContinuation(id, along: [], stoppingAt: offset)
        try yard.world.setTrafficControl(control)
        try yard.world.setTrainMovementRate(id, to: 1_024)
        try yard.world.assignTrain(id, to: line ?? yard.line)
        yard.trains.append(id)
        return id
    }

    /// A train standing on siding `edge` of the yard, by its end.
    @discardableResult
    private func stable(_ name: String, in yard: inout Yard, on edge: TrackEdgeID, line: LineID? = nil) throws -> TrainID {
        let berth = try XCTUnwrap(yard.world.berths(of: yard.depot, length: 1_024).first { $0.traversal.edge == edge && $0.traversal.direction == .forward })
        return try stand(name, in: &yard, on: edge, offset: berth.offset, line: line)
    }

    /// A run between B and C leaving at `minute`, 20 minutes on its way.
    private static func run(_ from: Int, at minute: Int64) -> LineRun {
        LineRun(from: from, to: 1 - from, times: [
            LineRunTime(arrival: minute * 60, departure: minute * 60), LineRunTime(arrival: (minute + 20) * 60, departure: (minute + 20) * 60),
        ])
    }

    /// Runs each way every `headway` minutes from `first` to `last`, the
    /// ones from C half an hour later, by the trains that came from B.
    private static func service(from first: Int64, to last: Int64, every headway: Int64) -> [LineRun] {
        stride(from: first, through: last, by: Int(headway)).flatMap { [run(0, at: $0), run(1, at: $0 + 30)] }
    }

    /// Every train as a line of its own, for a failure.
    private func state(_ yard: Yard) -> String {
        yard.trains.map { id in
            let train = yard.world.train(id: id)!
            let stops = train.timetable.compactMap { yard.world.station(id: $0.station)?.name }.joined(separator: " to ")
            return "\(id) \(stops): \(train.position.map { "\($0)" } ?? "off the track"), \(train.execution.map { "\($0)" } ?? "idle")"
        }.joined(separator: "\n")
    }

    // MARK: - The yard

    /// The inside sidings are read off the track, each with the headshunts
    /// it is reached from; a depot with its sidings straight off the lead
    /// has no yard, and so is run as before.
    func testTheYardIsReadOffTheTrack() throws {
        for headshunts in [1, 2] {
            let yard = try makeYard(headshunts: headshunts, runs: [])
            var paths = GameWorld.PathMemo()
            let found = try XCTUnwrap(yard.world.depotYard(yard.depot, length: 1_024, paths: &paths))
            XCTAssertEqual(found.turns, Dictionary(uniqueKeysWithValues: yard.inside.map { ($0, yard.headshunts) }))
            XCTAssertEqual(found.headshunts, Set(yard.headshunts))
            XCTAssertEqual(found.cutOff, [])
            let ordinary = try makeYard(headshunts: headshunts, plain: true, runs: [])
            var others = GameWorld.PathMemo()
            XCTAssertNil(ordinary.world.depotYard(ordinary.depot, length: 1_024, paths: &others))
            XCTAssertNil(yard.world.depotYard(yard.b, length: 1_024, paths: &paths), "a stop is no depot")
        }
    }

    // MARK: - In and out

    /// Three trains with no run to go on one headshunt: they run in one
    /// after another, turn round and are put away, and the last one stays
    /// on the headshunt, under every rule.
    func testTrainsRunInOneAfterAnotherAndArePutAway() throws {
        for (blocks, control) in [(true, true), (false, true), (false, false)] {
            // The next run is on the day after.
            var yard = try makeYard(runs: [Self.run(0, at: 540), Self.run(1, at: 570)], blockSections: blocks, control: control)
            let platforms = yard.world.berths(of: yard.b, length: 1_024).filter { $0.traversal.direction == .backward }.sorted { $0.traversal.edge < $1.traversal.edge }
            XCTAssertEqual(platforms.count, 2)
            for (name, berth) in zip(["T1", "T2"], platforms) {
                try stand(name, in: &yard, on: berth.traversal.edge, offset: berth.offset, backward: true)
            }
            let far = try XCTUnwrap(yard.world.berths(of: yard.c, length: 1_024).first { $0.traversal.direction == .backward })
            try stand("T3", in: &yard, on: far.traversal.edge, offset: far.offset, backward: true)
            var turned: Set<TrainID> = []
            for _ in 0..<120 {
                try yard.world.advance(ticks: 1)
                XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
                XCTAssertEqual(yard.world.deadlockedTrains(), [], state(yard))
                for id in yard.trains {
                    let train = try XCTUnwrap(yard.world.train(id: id))
                    if train.execution != nil, yard.world.yard(ofRun: train) == yard.depot { turned.insert(id) }
                }
            }
            XCTAssertEqual(Set(yard.trains.compactMap { yard.siding(of: $0) }), Set(yard.inside + yard.headshunts), state(yard))
            XCTAssertEqual(turned.count, 2, "two were put away inside")
        }
    }

    /// Two trains inside behind one headshunt, with runs ten minutes apart:
    /// each comes forward, turns round and is at the stop in time.
    func testTrainsInsideComeForwardOneAfterAnotherForTheirRuns() throws {
        for (blocks, control) in [(true, true), (false, true), (false, false)] {
            var yard = try makeYard(runs: [Self.run(0, at: 660), Self.run(0, at: 670)], blockSections: blocks, control: control)
            for (name, siding) in zip(["T1", "T2"], yard.inside) { try stable(name, in: &yard, on: siding) }
            var left: [Int64] = [], sent: Set<TrainID> = [], forward: Set<TrainID> = []
            for _ in 0..<80 {
                try yard.world.advance(ticks: 1)
                XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
                XCTAssertEqual(yard.world.deadlockedTrains(), [], state(yard))
                for id in yard.trains {
                    let train = try XCTUnwrap(yard.world.train(id: id))
                    guard case .travellingToStop? = train.execution else { continue }
                    if yard.world.yard(ofRun: train) == yard.depot { forward.insert(id) }
                    if !train.isDeadheading, sent.insert(id).inserted { left.append(yard.world.clock.now.seconds - train.timetable[0].departure.seconds) }
                }
            }
            XCTAssertEqual(forward, Set(yard.trains), state(yard))
            XCTAssertEqual(left.count, 2, state(yard))
            XCTAssertLessThanOrEqual(left.max() ?? .max, 2 * GameTime.secondsPerMinute)
        }
    }

    /// A train sent inside from its headshunt just as another runs in from
    /// the line waits for its way. It took the nearest berth of the depot
    /// free of the other's way instead, the one it stood on, and was there
    /// already: it stood on the headshunt for good, and a depot of eight
    /// trains with a service every eight minutes locked up for a night.
    func testATrainKeptFromItsSidingInsideWaitsAndIsNotLeftWhereItStands() throws {
        for blocks in [true, false] {
            var yard = try makeYard(headshunts: 2, runs: [Self.run(0, at: 540), Self.run(1, at: 570)], blockSections: blocks)
            let platform = try XCTUnwrap(yard.world.berths(of: yard.b, length: 1_024).first { $0.traversal.direction == .backward })
            let coming = try stand("T1", in: &yard, on: platform.traversal.edge, offset: platform.offset, backward: true)
            let leaving = try stable("T2", in: &yard, on: yard.headshunts[0])
            var together = false
            for _ in 0..<20 {
                try yard.world.advance(ticks: 1)
                let first = try XCTUnwrap(yard.world.train(id: coming)), second = try XCTUnwrap(yard.world.train(id: leaving))
                if first.execution != nil, second.execution != nil { together = true }
                if second.execution == nil, yard.world.yard(ofRun: second) != nil {
                    XCTAssertTrue(yard.inside.contains { $0 == yard.siding(of: leaving) }, state(yard))
                }
            }
            XCTAssertTrue(together, "the two are on their way at once")
            XCTAssertEqual(Set([coming, leaving].compactMap { yard.siding(of: $0) }), Set(yard.inside), state(yard))
        }
    }

    // MARK: - Who may stand in whose way

    /// With a train of line L inside and one of line `other` or L at B, on
    /// the platform `nearest` the depot or the other, with nothing to do for
    /// two hours and more: where the two stand after 45 minutes, and what
    /// they were sent on in four hours.
    private func withOneOutside(other: Bool, nearest: Bool, control: Bool) throws -> (yard: Yard, inside: TrainID, outside: TrainID, stood: [TrackEdgeID?], services: [TrainID], runs: [TrainID: Int]) {
        var yard = try makeYard(inside: 1, runs: [Self.run(0, at: 780), Self.run(0, at: 800)], blockSections: control, control: control)
        let second = try yard.world.createLine(named: "M", stops: [yard.b, yard.c]).id
        try yard.world.setLineRuns(second, to: [Self.run(0, at: 540)])
        try yard.world.setLineDepots(second, to: [yard.depot])
        let first = try stable("T1", in: &yard, on: yard.inside[0])
        // The straight track, built first, is the nearest.
        let platforms = yard.world.berths(of: yard.b, length: 1_024).filter { $0.traversal.direction == .backward }.sorted { $0.traversal.edge < $1.traversal.edge }
        XCTAssertEqual(platforms.count, 2)
        let platform = platforms[nearest ? 0 : 1]
        let last = try stand("T2", in: &yard, on: platform.traversal.edge, offset: platform.offset, backward: true, line: other ? second : yard.line)
        var stood: [TrackEdgeID?] = [], services: [TrainID] = [], runs: [TrainID: Int] = [:], before: [TrainID: [ScheduledStop]] = [:]
        for minute in 1...240 {
            try yard.world.advance(ticks: 1)
            if minute == 45 { stood = [first, last].map { yard.siding(of: $0) } }
            for id in [first, last] {
                let train = try XCTUnwrap(yard.world.train(id: id))
                guard train.timetable != before[id, default: []] else { continue }
                before[id] = train.timetable
                if train.isDeadheading { runs[id, default: 0] += 1 } else { services.append(id) }
            }
        }
        return (yard, first, last, stood, services, runs)
    }

    /// A second train of the line inside runs in to the one headshunt and
    /// leaves first. One of another line is not sent in, where it would shut
    /// the first in until its own next run.
    func testOnlyATrainOfTheSameLineStandsBeforeOneInside() throws {
        for control in [true, false] {
            let same = try withOneOutside(other: false, nearest: true, control: control)
            XCTAssertEqual(same.stood, [same.yard.inside[0], same.yard.headshunts[0]], state(same.yard))
            XCTAssertEqual(same.services, [same.outside, same.inside], state(same.yard))
            let other = try withOneOutside(other: true, nearest: false, control: control)
            XCTAssertEqual(other.stood, [other.yard.inside[0], nil], state(other.yard))
            XCTAssertEqual(other.services.first, other.inside, state(other.yard))
        }
    }

    /// A train kept from its way out by one at B that wants in, and has no
    /// siding to run in to, stays inside, as one of any depot does: it does
    /// not run to the headshunt and back for as long as that one stands
    /// there.
    func testATrainWithNoWayOutStaysInside() throws {
        let found = try withOneOutside(other: true, nearest: true, control: true)
        XCTAssertEqual(found.services, [], state(found.yard))
        XCTAssertEqual(found.runs, [:], state(found.yard))
        XCTAssertEqual(found.yard.siding(of: found.inside), found.yard.inside[0], state(found.yard))
    }

    /// Two trains one behind the other on a siding inside: the one by the
    /// points comes forward first, whichever has the lower ID, and back in
    /// for the night both stand inside again.
    func testOfTwoOnASidingInsideTheOneByThePointsComesForwardFirst() throws {
        var yard = try makeYard(inside: 1, slots: 2, runs: [Self.run(0, at: 660), Self.run(0, at: 675), Self.run(1, at: 700), Self.run(1, at: 715)])
        // The siding runs off east: the points are at its west end.
        for slot in yard.world.depotStablingSlots(yard.depot, length: 1_024).filter({ $0.edge == yard.inside[0] && $0.direction == .forward }).sorted(by: { $0.end > $1.end }) {
            try stand("T", in: &yard, on: yard.inside[0], offset: slot.end)
        }
        XCTAssertEqual(yard.trains.count, 2)
        var sent: [TrainID] = []
        for _ in 0..<200 {
            try yard.world.advance(ticks: 1)
            XCTAssertEqual(yard.world.deadlockedTrains(), [], state(yard))
            for id in yard.trains where !sent.contains(id) {
                let train = try XCTUnwrap(yard.world.train(id: id))
                if case .travellingToStop? = train.execution, !train.isDeadheading { sent.append(id) }
            }
        }
        XCTAssertEqual(sent, [yard.trains[1], yard.trains[0]], state(yard))
        XCTAssertEqual(yard.trains.map { yard.siding(of: $0) }, [yard.inside[0], yard.inside[0]], state(yard))
    }

    // MARK: - Days of service

    /// What two days with a full depot came to.
    private struct Days {
        var departures = 0
        /// Departures more than two minutes late.
        var late = 0
        /// Minutes with trains in a deadlock.
        var deadlocked = 0
    }

    /// Two days from 10:00 of runs each way every `headway` minutes, by a
    /// train on every place of the depot.
    private func days(headshunts: Int, slots: Int64, headway: Int64, plain: Bool, blockSections: Bool, control: Bool) throws -> Days {
        var yard = try makeYard(
            headshunts: headshunts, slots: slots, plain: plain, runs: Self.service(from: 360, to: 1_320, every: headway), blockSections: blockSections, control: control
        )
        for siding in yard.inside + yard.headshunts {
            for slot in yard.world.depotStablingSlots(yard.depot, length: 1_024) where slot.edge == siding && slot.direction == .forward {
                try stand("T", in: &yard, on: siding, offset: slot.end)
            }
        }
        var days = Days(), last: [TrainID: [ScheduledStop]] = [:]
        for minute in 1...2_880 {
            try yard.world.advance(ticks: 1)
            for id in yard.trains {
                let train = try XCTUnwrap(yard.world.train(id: id))
                guard !train.isDeadheading, case .travellingToStop? = train.execution, train.timetable != last[id] else { continue }
                last[id] = train.timetable
                days.departures += 1
                if yard.world.clock.now.seconds > train.timetable[0].departure.seconds + 120 { days.late += 1 }
            }
            if !yard.world.deadlockedTrains().isEmpty { days.deadlocked += 1 }
            if minute % 60 == 0 { XCTAssertEqual(WorldInvariants.violations(in: yard.world), []) }
            // At four in the morning every train stands on a siding.
            if minute % 1_440 == 1_080 { XCTAssertTrue(yard.trains.allSatisfy { yard.siding(of: $0) != nil }, state(yard)) }
        }
        return days
    }

    /// Trains every 20 minutes for two days from a depot with four of its
    /// six places inside: as many leave as from one with its sidings
    /// straight off the lead, none is ever in a deadlock, and by night all
    /// are put away.
    private func checkDaysOfService(blockSections: Bool, control: Bool, line: UInt = #line) throws {
        let yard = try days(headshunts: 1, slots: 2, headway: 20, plain: false, blockSections: blockSections, control: control)
        let plain = try days(headshunts: 1, slots: 2, headway: 20, plain: true, blockSections: blockSections, control: control)
        XCTAssertEqual(yard.departures, plain.departures, line: line)
        XCTAssertEqual(yard.deadlocked, 0, line: line)
    }

    func testDaysOfServiceUnderRealisticRules() throws { try checkDaysOfService(blockSections: true, control: true) }

    func testDaysOfServiceUnderSimpleRules() throws { try checkDaysOfService(blockSections: false, control: true) }

    func testDaysOfServiceWithoutTrafficControl() throws { try checkDaysOfService(blockSections: false, control: false) }

    // MARK: - The search for a deadlock

    /// Decision 2171: several lines of one yard ask whether a train of a
    /// deadlock wants in, minute after minute. However many ask in one look
    /// at the world, the deadlock is searched for once; every line is told
    /// what it is told asking alone; every answer is that of a search of its
    /// own (`AnswerAudit`), and the trains end where they do unchecked.
    func testADeadlockIsSearchedForOnceForAWorld() throws {
        for (blocks, control) in [(true, true), (false, true), (false, false)] {
            var yard = try makeYard(headshunts: 2, slots: 2, runs: Self.service(from: 660, to: 900, every: 24), blockSections: blocks, control: control)
            var others: [LineID] = []
            for (index, first) in [Int64(668), 676].enumerated() {
                let line = try yard.world.createLine(named: "M\(index)", stops: [yard.b, yard.c]).id
                try yard.world.setLineRuns(line, to: Self.service(from: first, to: 900, every: 24))
                try yard.world.setLineDepots(line, to: [yard.depot])
                others.append(line)
            }
            let lines = [yard.line] + others
            for (index, siding) in (yard.inside + yard.headshunts).enumerated() {
                try stable("T\(index)", in: &yard, on: siding, line: lines[index % lines.count])
            }
            let start = yard.world
            func played() throws -> GameWorld {
                var world = start
                for _ in 0..<360 { try world.advance(ticks: 1) }
                return world
            }
            let name = "blocks \(blocks), control \(control)"
            let (checked, whole) = try AnswerAuditTests.audited { try played() }
            XCTAssertGreaterThan(whole.deadlocksSearched, 0, name)

            var world = start, kept = 0
            for _ in 0..<360 {
                try world.advance(ticks: 1)
                let ((), look) = AnswerAuditTests.audited {
                    var memo = GameWorld.DispatchMemo()
                    for line in world.lines {
                        var alone = GameWorld.DispatchMemo()
                        let move = GameWorld.$answerAudit.withValue(nil) { world.runDepotMove(of: line, memo: &alone) }
                        let asked = world.runDepotMove(of: line, memo: &memo)
                        XCTAssertEqual(asked?.index, move?.index, name)
                        XCTAssertEqual(asked?.trip, move?.trip, name)
                    }
                }
                XCTAssertLessThanOrEqual(look.deadlocksSearched, 1, "\(name): one world, one search")
                kept += look.deadlocksKept
            }
            XCTAssertGreaterThan(kept, 0, "\(name): several lines ask of one world")
            XCTAssertEqual(world, checked, name)
        }
    }

    // MARK: - Batches and saves

    /// A batch of hours ends where single minutes do, and a save made at
    /// any moment of them loads and goes on the same way.
    func testABatchEndsWhereMinutesDoAndASaveLoads() throws {
        var yard = try makeYard(slots: 2, runs: Self.service(from: 660, to: 900, every: 20))
        for siding in yard.inside + yard.headshunts { try stable("T", in: &yard, on: siding) }
        var batched = yard.world, inside = 0
        for _ in 0..<16 {
            for _ in 0..<45 { try yard.world.advance(ticks: 1) }
            try batched.advance(ticks: 45)
            XCTAssertEqual(batched, yard.world)
            if yard.trains.contains(where: { yard.world.train(id: $0).flatMap { yard.world.yard(ofRun: $0) } != nil }) { inside += 1 }
            let data = try JSONEncoder().encode(SavedGame(world: batched))
            batched = try JSONDecoder().decode(SavedGame.self, from: data).world
            XCTAssertEqual(batched, yard.world)
        }
        XCTAssertGreaterThan(inside, 0)
    }
}
