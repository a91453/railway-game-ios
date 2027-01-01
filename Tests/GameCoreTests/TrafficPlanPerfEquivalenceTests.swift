import Foundation
@testable import GameCore
import XCTest

/// Decision 2543: the traffic plan's headway overtakes look at whole
/// numbers before tracks and read the plan's points by station, the pairs
/// of services an overtake may be planned for are worked out again only for
/// a service on another run, and the meets and overtakes are kept from one
/// ``GameWorld/advance(ticks:)`` to the next. Each is checked here against
/// the code it replaced, kept word for word at the end of this file, and
/// whole games against games that keep nothing, down to the bytes of their
/// saves.
final class TrafficPlanPerfEquivalenceTests: XCTestCase {
    /// Double track with a loop where stopping trains stand aside for an
    /// express at a headway; the same with real runs; both at once; and
    /// meets on single track.
    private static func worlds() throws -> [(name: String, world: GameWorld)] {
        var worlds: [(name: String, world: GameWorld)] = []
        for loopBetween in [false, true] {
            worlds.append(("headway, loop between \(loopBetween)", try LocalPassTests.running(loopBetween: loopBetween).world))
        }
        for blocks in [false, true] {
            worlds.append(("runs, block sections \(blocks)", try lateLocal(blocks: blocks)))
            worlds.append(("runs and a headway, block sections \(blocks)", try mixed(blocks: blocks)))
            worlds.append(("single-track meets, block sections \(blocks)", try meeting(blocks: blocks)))
        }
        // A tick of a minute, as the game plays.
        for index in worlds.indices { worlds[index].world.setSpeed(.normal) }
        return worlds
    }

    /// Two lines of real runs: the stopping train is put on its line at
    /// 15:00, late, and the express comes up behind it.
    private static func lateLocal(blocks: Bool) throws -> GameWorld {
        var (world, local, _, _, line) = try LiveOvertakeTests.runs()
        world.setBlockSections(blocks)
        world.setSpeed(.normal)
        try world.advance(ticks: 15)
        try world.assignTrain(local, to: line)
        return world
    }

    /// The line at a headway, its westbound stopping train on a line of
    /// real runs of its own.
    private static func mixed(blocks: Bool) throws -> GameWorld {
        var (world, local, express, ids) = try LocalPassTests.running()
        let westbound = try XCTUnwrap(world.trains.first { $0.id != local && $0.id != express }).id
        func at(_ seconds: Int64) -> LineRunTime { LineRunTime(arrival: seconds, departure: seconds) }
        let line = try world.createLine(named: "Runs", stops: [ids[4], ids[0]]).id
        try world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: [at(300), at(1_200)]), LineRun(from: 1, to: 0, times: [at(1_500), at(2_400)])])
        try world.unassignTrain(westbound)
        try world.assignTrain(westbound, to: line)
        world.setBlockSections(blocks)
        return world
    }

    /// Two trains that meet on single track, again and again.
    private static func meeting(blocks: Bool) throws -> GameWorld {
        var world = try ScheduledTrafficTests.repeatingMeet()
        world.setBlockSections(blocks)
        return world
    }

    private static func bytes(_ world: GameWorld) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(SavedGame(world: world))
    }

    /// The waits planned, in order, from the trains as they are and as they
    /// might be: earlier, later, with their visits forgotten.
    func testTheHeadwayOvertakesAreTheOnesPlannedBefore() throws {
        var planned = 0, none = 0
        for (name, start) in try Self.worlds() {
            var world = start, random = SplitMix64(seed: 2_543)
            for step in 0..<90 {
                try world.advance(ticks: 1)
                var parts = GameWorld.TrafficParts(), paths = GameWorld.PathMemo()
                let plan = world.trafficPlan(parts: &parts, paths: &paths, headwayOvertakes: false)
                for variant in 0..<6 {
                    var given = plan
                    if variant > 0 {
                        for s in given.services.indices {
                            let shift = Int64(random.below(900)) - 200
                            if var times = given.services[s].train.times {
                                times.arrival = GameTime(seconds: max(0, times.arrival.seconds + shift))
                                times.departure = times.departure.map { GameTime(seconds: max(0, $0.seconds + shift)) }
                                given.services[s].train.times = times
                            }
                            if random.below(3) == 0 { given.services[s].train.trafficVisits = [] }
                        }
                    }
                    var before = given, now = given, unindexed = given
                    world.originalHeadwayOvertakes(&before)
                    world.planHeadwayOvertakes(&now, index: GameWorld.TrafficPointIndex(given))
                    world.planHeadwayOvertakes(&unindexed)
                    XCTAssertEqual(now.waits, before.waits, "\(name), step \(step), variant \(variant)")
                    XCTAssertEqual(unindexed.waits, before.waits, "\(name), step \(step), variant \(variant), no index")
                    if before.waits.count > given.waits.count { planned += 1 } else { none += 1 }
                }
            }
        }
        XCTAssertGreaterThan(planned, 100, "no overtake was ever planned, so nothing was compared")
        XCTAssertGreaterThan(none, 100)
    }

    /// Services come, go and change runs; the pairs kept are those worked
    /// out for the plan from nothing, in the same order.
    func testThePairsKeptAreThePairsWorkedOutAfresh() throws {
        var compared = 0, kept = 0
        for (name, start) in try Self.worlds() {
            var world = start, random = SplitMix64(seed: 1_199)
            var table = GameWorld.TrafficPairTable()
            for step in 0..<90 {
                try world.advance(ticks: 1)
                let whole = world.trafficPlan()
                for _ in 0..<3 {
                    var plan = whole
                    plan.services = whole.services.filter { _ in random.below(4) > 0 }
                    let runs = plan.services.map { GameWorld.TrafficParts.Run($0.train, cycle: $0.points[0].cycle) }
                    kept += runs.filter { run in table.services.contains { $0.run == run } }.count
                    var lines = GameWorld.TrainLineIndex(), others = GameWorld.TrainLineIndex()
                    let now = world.trafficOvertakeContext(for: plan, runs: runs, kept: &table, lines: &lines, index: .init(plan))
                    let before = world.originalOvertakeContext(for: plan, lines: &others)
                    XCTAssertTrue(Self.same(now.pairs, before.pairs), "\(name), step \(step)")
                    compared += before.pairs.count
                }
            }
        }
        XCTAssertGreaterThan(compared, 0, "no two services shared a way, so nothing was compared")
        XCTAssertGreaterThan(kept, 0, "no service was ever kept")
    }

    private static func same(_ a: [GameWorld.TrafficOvertakeContext.Pair], _ b: [GameWorld.TrafficOvertakeContext.Pair]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { x, y in
            x.ia == y.ia && x.ib == y.ib && x.physical == y.physical && x.timetabled == y.timetabled && TrafficPairsTests.same(x.runs, y.runs)
        }
    }

    /// What is kept of the ways through the stations, shared by the trains
    /// that run alike, is what each train's own search finds.
    func testTheTracksSharedAreTheTracksEachTrainFinds() throws {
        var found = 0, shared = 0
        for (name, start) in try Self.worlds() {
            var world = start, parts = GameWorld.TrafficParts(), paths = GameWorld.PathMemo()
            for step in 0..<18 {
                try world.advance(ticks: 5)
                var plan = world.trafficPlan(parts: &parts, paths: &paths)
                for s in plan.services.indices {
                    let service = plan.services[s]
                    for j in service.points.indices {
                        for berth in world.berths(of: service.points[j].station, length: service.train.length) {
                            if plan.trackSpecs[world.trafficTrackSpec(service, at: j, berth: berth)]?.track != nil { shared += 1 }
                            let track = world.keptTrafficTrack(&plan, service: s, at: j, berth: berth)
                            let fresh = world.trafficTrack(service, at: j, berth: berth)
                            XCTAssertEqual(track?.berth, fresh?.berth, "\(name), step \(step)")
                            XCTAssertEqual(track?.body, fresh?.body, "\(name), step \(step)")
                            XCTAssertEqual(track?.route, fresh?.route, "\(name), step \(step)")
                            XCTAssertEqual(world.keptTrackDirections(&plan, service: s, at: j, berth: berth),
                                           world.trafficTrackDirections(service, at: j, berth: berth), "\(name), step \(step)")
                            if fresh != nil { found += 1 }
                        }
                    }
                    XCTAssertEqual(world.trafficNominalDirections(&plan, service: s), service.points.indices.reduce(into: []) {
                        $0.formUnion(world.trafficTrackDirections(service, at: $1, berth: service.points[$1].berth))
                    }, "\(name), step \(step)")
                }
            }
        }
        XCTAssertGreaterThan(found, 0)
        XCTAssertGreaterThan(shared, 0, "nothing was shared, so nothing was compared")
    }

    /// A plan with no services, one, or two that share nothing has no pair
    /// and no overtake.
    func testPlansWithNothingToPairPlanNothing() throws {
        let world = try LocalPassTests.running().world
        var moving = world
        try moving.advance(ticks: 1_200)
        let whole = moving.trafficPlan()
        XCTAssertGreaterThanOrEqual(whole.services.count, 2)
        for count in 0...1 {
            var plan = whole
            plan.services = Array(whole.services.prefix(count))
            plan.waits = []
            moving.planHeadwayOvertakes(&plan)
            XCTAssertEqual(plan.waits, [])
            XCTAssertFalse(moving.planTrafficOvertakes(&plan))
            var lines = GameWorld.TrainLineIndex()
            XCTAssertTrue(moving.trafficOvertakeContext(for: plan, lines: &lines).pairs.isEmpty)
        }
        XCTAssertEqual(GameWorld.trafficPartners([]), [])
        XCTAssertEqual(GameWorld.trafficPartners([[:], [:]]), [[], []])
    }

    /// A game that keeps its plan from call to call, one that keeps nothing
    /// and one whose every kept answer is worked out again run to the same
    /// saves, byte for byte, with the same waits on the way; also when block
    /// sections, which the overtakes of real timetables read, are switched
    /// between two calls.
    func testWholeGamesKeepingThePlanSaveTheSameBytes() throws {
        for (name, start) in try Self.worlds() {
            var keeping = start, forgetting = start, audited = start
            var waits = 0, coresKept = 0
            for step in 0..<90 {
                if step == 60 {
                    for blocks in [!start.blockSections] {
                        keeping.setBlockSections(blocks); forgetting.setBlockSections(blocks); audited.setBlockSections(blocks)
                    }
                }
                forgetting.routeMemo = GameWorld.RouteMemo()
                try keeping.advance(ticks: 1)
                try forgetting.advance(ticks: 1)
                coresKept += try AnswerAuditTests.audited { try audited.advance(ticks: 1) }.audit.trafficCoresKept
                XCTAssertEqual(keeping.scheduledTrafficWaits(), forgetting.scheduledTrafficWaits(), "\(name), step \(step)")
                var bare = keeping
                bare.routeMemo = GameWorld.RouteMemo()
                XCTAssertEqual(keeping.scheduledTrafficWaits(), bare.scheduledTrafficWaits(), "\(name), step \(step), from nothing")
                waits += keeping.scheduledTrafficWaits().count
                if step % 15 == 14 {
                    let saved = try Self.bytes(keeping)
                    XCTAssertEqual(saved, try Self.bytes(forgetting), "\(name), step \(step)")
                    XCTAssertEqual(saved, try Self.bytes(audited), "\(name), step \(step), audited")
                }
            }
            XCTAssertGreaterThan(waits, 0, "\(name): no wait was ever planned")
            XCTAssertGreaterThan(coresKept, 0, "\(name): no plan was ever kept")
        }
    }
}

// MARK: - The code before decision 2543

extension GameWorld {
    func originalHeadwayOvertakes(_ plan: inout TrafficPlan, index: TrafficPointIndex? = nil) {
        // Decision 1199 (TICK-PERF): compute `progress` once per service,
        // index eligible services by station so only trains sharing `slow`'s
        // current station are checked, and precompute `followsRealTimetable`.
        var headway: Set<TrainID> = []
        for line in lines {
            for service in 0..<line.serviceCount { headway.formUnion(line.trains(ofService: service)) }
        }
        var eligible: [Int] = []
        var progresses: [Int: (point: Int, waiting: Bool, late: Int64)] = [:]
        for s in plan.services.indices {
            let train = plan.services[s].train
            guard headway.contains(train.id), train.timetablePeriod == nil, !train.isDeadheading,
                  let prog = progress(of: plan.services[s]) else { continue }
            eligible.append(s)
            progresses[s] = prog
        }
        guard eligible.count >= 2 else { return }
        var byStation: [StationID: [Int]] = [:]
        var realTimetable: [Int: Bool] = [:]
        realTimetable.reserveCapacity(eligible.count)
        for s in eligible {
            realTimetable[s] = followsRealTimetable(plan.services[s].train)
            var seen: Set<StationID> = []
            for p in plan.services[s].points where seen.insert(p.station).inserted {
                byStation[p.station, default: []].append(s)
            }
        }
        var proposals: [(slow: Int, point: Int, wait: ScheduledTrafficWait, pass: Int64)] = []
        for slow in eligible {
            let at = plan.services[slow].points[progresses[slow]!.point].station
            guard let candidates = byStation[at] else { continue }
            let slowReal = realTimetable[slow]!
            for fast in candidates where fast != slow {
                guard let proposal = originalHeadwayOvertake(&plan, slow: slow, fast: fast, progresses: progresses,
                                                     timetabled: slowReal || realTimetable[fast]!, index: index) else { continue }
                // One wait at a point: for the train that comes first.
                if let old = proposals.firstIndex(where: { $0.slow == slow && $0.point == proposal.point }) {
                    if proposal.pass < proposals[old].pass { proposals[old] = (slow, proposal.point, proposal.wait, proposal.pass) }
                } else {
                    proposals.append((slow, proposal.point, proposal.wait, proposal.pass))
                }
            }
        }
        for proposal in proposals {
            let wait = proposal.wait
            guard !plan.waits.contains(where: { $0.train == wait.train && $0.station == wait.station && $0.stop == wait.stop && $0.cycle == wait.cycle }) else { continue }
            plan.waits.append(wait)
        }
    }

    func originalHeadwayOvertake(_ plan: inout TrafficPlan, slow s: Int, fast f: Int,
                         progresses: [Int: (point: Int, waiting: Bool, late: Int64)] = [:],
                         timetabled precomputedTimetabled: Bool? = nil,
                         index: TrafficPointIndex? = nil) -> (point: Int, wait: ScheduledTrafficWait, pass: Int64)? {
        let l = plan.services[s], x = plan.services[f]
        guard let lp = progresses[s] ?? progress(of: l), let fp = progresses[f] ?? progress(of: x), let arrived = l.train.times?.arrival else { return nil }
        let at = l.points[lp.point]
        // The fast one's point at the slow one's call, on the same track (or
        // the straight through track beside the slow one's loop), not yet passed.
        guard let start = x.points.indices.first(where: { $0 >= fp.point && x.points[$0].station == at.station }),
              sameTrafficCorridor(&plan, s, lp.point, f, start),
              !x.train.trafficVisits.contains(where: { $0.station == at.station && $0.stop == x.points[start].stop && $0.cycle == x.points[start].cycle && $0.departure != nil })
        else { return nil }
        // Behind: it cannot come past the call while the slow one stands
        // on the track there, so it comes after the slow one arrived. Two
        // waiting at one call leave in their trips' order; of two that have
        // left it, the later is behind.
        if start == fp.point, fp.waiting {
            guard !lp.waiting || at.departure + lp.late < x.points[start].departure + fp.late else { return nil }
        } else if start == fp.point {
            guard !lp.waiting, let left = l.train.times?.departure, let followed = x.train.times?.departure, left < followed else { return nil }
        } else {
            guard start > fp.point, x.points[start].arrival + fp.late >= arrived.seconds || keptBehind(s, lp, f, fp, start, plan: &plan) else { return nil }
        }
        // The points both run through next, along the same corridor.
        var common: [(l: Int, x: Int)] = [(lp.point, start)]
        while let last = common.last, last.l + 1 < l.points.count, last.x + 1 < x.points.count,
              l.points[last.l + 1].station == x.points[last.x + 1].station,
              sameTrafficCorridor(&plan, s, last.l + 1, f, last.x + 1) {
            common.append((last.l + 1, last.x + 1))
        }
        // The first point the fast one would reach before the slow one has
        // left it, within 25 km. Decision 542: of a line with runs, a point
        // the fast one would also leave first, and go on from. Two runs of
        // one stopping pattern both standing at the terminus they start
        // from are not an overtake (the one behind comes in before the one
        // ahead leaves, but leaves after it), nor is a run that ends there.
        // L6-5: either of the two, as a line of the player's at a headway
        // can share track with one of runs.
        let timetabled = precomputedTimetabled ?? (followsRealTimetable(l.train) || followsRealTimetable(x.train))
        var caught: Int?
        var look: Int64 = 0
        for (n, c) in common.enumerated() {
            if n > 0 { look += l.points[c.l].distance }
            if look > 25 * 64_000 { break }
            if n == 0, !lp.waiting { continue }
            let leaves = l.points[c.l].departure + lp.late
            if x.points[c.x].arrival + fp.late < leaves, !timetabled || (x.points[c.x].departure + fp.late < leaves && c.x + 1 < x.points.count) { caught = n; break }
        }
        guard let caught else { return nil }
        // The slow one's route is chosen as it leaves a call, so it can
        // stand aside only beyond the call it waits at or left, or at that
        // call if it already stands on a siding there. Decision 542: or on
        // the way to the call it travels to: the route it set off on may
        // already go to a siding there (the wait was planned before it
        // left), or it turns aside while it still can (see
        // ``standingAsideOnTheWay(_:plan:memo:)``).
        func choosable(_ n: Int) -> Bool {
            let p = l.points[common[n].l]
            guard n == 0 else { return p.stop > at.stop }
            guard lp.waiting, case .onEdge(let standing, _)? = l.train.position else { return false }
            // Decision 542: off the straight track and off the passing
            // train's track, so the fast train passes unobstructed.
            return standing.edge != x.points[start].berth.traversal.edge && standing.edge != keptStraightBerth(&plan, service: s, at: lp.point).traversal.edge
        }
        func usable(_ n: Int) -> Bool {
            let c = common[n]
            return choosable(n) && trafficHasSiding(at: l.points[c.l], train: l.train, known: &plan.hasSiding)
                && overtakeTrackFree(&plan, service: s, at: c.l, departure: max(l.points[c.l].departure, x.points[c.x].departure + fp.late - lp.late + 30), index: index)
        }
        var chosen = stride(from: caught, through: 0, by: -1).first(where: usable)
        if chosen == nil {
            var ahead: Int64 = 0
            for n in common.indices where n > caught {
                ahead += l.points[common[n].l].distance
                if ahead > 25 * 64_000 { break }
                if usable(n) { chosen = n; break }
            }
        }
        guard let chosen else { return nil }
        let c = common[chosen], p = l.points[c.l], q = x.points[c.x]
        let wait = ScheduledTrafficWait(train: l.train.id, station: p.station, stop: p.stop, cycle: p.cycle,
                                        other: x.train.id, otherStop: q.stop, otherCycle: q.cycle,
                                        kind: .overtake, departure: GameTime(seconds: p.departure), clearance: 30,
                                        hold: Self.timetabledOvertakeHold)
        return (c.l, wait, q.arrival + fp.late)
    }

    func originalOvertakeContext(for plan: TrafficPlan, lines known: inout TrainLineIndex, index: TrafficPointIndex? = nil) -> TrafficOvertakeContext {
        let prefers = plan.services.map { hasRoutePreferences($0.train, known: &known) }
        let first = plan.services.map { service in
            service.points.indices.reversed().reduce(into: [StationID: Int]()) { $0[service.points[$1].station] = $1 }
        }
        let partners = Self.trafficPartners(first)
        let directed = prefers.contains(true) ? plan.services.map(Self.trafficRuns) : []
        let real = blockSections ? plan.services.map { followsRealTimetable($0.train) } : []
        var pairs: [TrafficOvertakeContext.Pair] = []
        for ia in plan.services.indices {
            for ib in partners[ia] {
                let physical = prefers[ia] || prefers[ib]
                let rawRuns: [[(ai: Int, bi: Int)]]
                if physical {
                    rawRuns = preferredTrafficCommon(plan.services[ia], directed[ia], plan.services[ib], directed[ib])
                } else {
                    var common: [(ai: Int, bi: Int)] = []
                    for (j, p) in plan.services[ib].points.enumerated() {
                        if let i = first[ia][p.station] { common.append((i, j)) }
                    }
                    rawRuns = [common]
                }
                let valid = rawRuns.filter { common in
                    common.count >= 2 && zip(common, common.dropFirst()).allSatisfy({ $0.ai < $1.ai })
                }
                if !valid.isEmpty {
                    pairs.append(.init(ia: ia, ib: ib, physical: physical, timetabled: blockSections && real[ia] && real[ib], runs: valid))
                }
            }
        }
        return TrafficOvertakeContext(pairs: pairs, index: index ?? TrafficPointIndex(plan))
    }
}
