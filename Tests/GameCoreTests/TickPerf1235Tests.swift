import Foundation
@testable import GameCore
import XCTest

/// Decision 1235 (TICK-PERF-2): a traffic plan's points are known by
/// station (``GameWorld/TrafficPointIndex``), so its moves, assigned
/// sidings and free overtaking tracks go through one station's points
/// rather than every point of every service, and the way to a berth clear
/// of an overtake reads the other trains' ways from the step's memo
/// rather than a memo of its own. Each is checked here against what it
/// replaced, and a day of overtakes runs to the same world under the
/// audit that makes the same checks inside the game's own step
/// (``GameWorld/AnswerAudit``; `SAVED_WORLD_AUDIT=1` makes them over a
/// saved game).
final class TickPerf1235Tests: XCTestCase {
    /// Worlds with plans to ask: decision 366's line, where stopping
    /// trains stand aside for an express, with and without a loop between
    /// stations, and a grid of single-track meets.
    private func worlds() throws -> [(name: String, world: GameWorld, steps: Int, every: Int)] {
        var worlds: [(name: String, world: GameWorld, steps: Int, every: Int)] = []
        for loopBetween in [false, true] {
            worlds.append(("local pass, loop between \(loopBetween)", try LocalPassTests.running(loopBetween: loopBetween).world, 1_800, 45))
        }
        for blocks in [false, true] {
            worlds.append(("meets, block sections \(blocks)", try TickScaleReportTests.world(trains: 12, layout: .meet, blocks: blocks, budget: 900), 120, 12))
        }
        return worlds
    }

    /// Calls `body` with the world and its plan at intervals.
    private func eachPlan(_ body: (String, GameWorld, GameWorld.TrafficPlan) throws -> Void) throws {
        for (name, start, steps, every) in try worlds() {
            var world = start
            for step in 0..<steps {
                try world.advance(ticks: 1)
                guard step % every == 0 else { continue }
                var parts = GameWorld.TrafficParts(), paths = GameWorld.PathMemo()
                try body("\(name), step \(step)", world, world.trafficPlan(parts: &parts, paths: &paths))
            }
        }
    }

    func testAPlansPointsByStationAreThoseAScanFindsInItsOrder() throws {
        var found = 0
        try eachPlan { name, _, plan in
            let index = GameWorld.TrafficPointIndex(plan)
            let stations = Set(plan.services.flatMap { $0.points.map(\.station) })
            for station in stations {
                var scanned: [GameWorld.TrafficMeetIndex.Found] = []
                for s in plan.services.indices {
                    for j in plan.services[s].points.indices where plan.services[s].points[j].station == station {
                        scanned.append(.init(service: s, point: j))
                    }
                }
                XCTAssertEqual(index.points(at: station), scanned, "\(name), station \(station)")
                found += scanned.count
            }
        }
        XCTAssertGreaterThan(found, 0, "no plan had a point, so nothing was checked")
    }

    func testMovesSidingsAndFreeTracksFromAStationsPointsAreThoseAScanFinds() throws {
        var moves = 0, sidings = 0, free = 0, taken = 0
        try eachPlan { name, world, plan in
            let index = GameWorld.TrafficPointIndex(plan)
            // One plan asked with the index and one without, each keeping
            // what it found from point to point as the game's own does.
            var indexed = plan, scanned = plan
            for s in plan.services.indices {
                for j in plan.services[s].points.indices {
                    let point = plan.services[s].points[j], at = "\(name), service \(s), point \(j)"
                    let byStation = world.trafficMoves(&indexed, service: s, at: j, index: index)
                    XCTAssertTrue(GameWorld.sameTracks(byStation, world.trafficMoves(&scanned, service: s, at: j)), at)
                    moves += byStation.count
                    let siding = world.trafficAssignedSiding(plan, service: s, at: j, index: index)
                    XCTAssertEqual(siding, world.trafficAssignedSiding(plan, service: s, at: j), at)
                    if siding { sidings += 1 }
                    XCTAssertTrue(GameWorld.sameTracks(world.trafficOvertakeTracks(&indexed, service: s, at: j, index: index),
                                                       world.trafficOvertakeTracks(&scanned, service: s, at: j)), at)
                    for later: Int64 in [0, 90, 900] {
                        let departure = point.departure + later
                        let isFree = world.overtakeTrackFree(&indexed, service: s, at: j, departure: departure, index: index)
                        XCTAssertEqual(isFree, world.overtakeTrackFree(&scanned, service: s, at: j, departure: departure), "\(at), \(later) s later")
                        if isFree { free += 1 } else { taken += 1 }
                    }
                }
            }
        }
        XCTAssertGreaterThan(moves, 0, "no point had a move, so nothing was compared")
        XCTAssertGreaterThan(free, 0, "no overtaking track was ever free")
        XCTAssertGreaterThan(taken, 0, "no overtaking track was ever taken")
        _ = sidings
    }

    func testABerthPathWithASharedMemoIsThePathWithAMemoOfItsOwn() throws {
        var paths = 0
        try eachPlan { name, world, plan in
            // One memo for every train and station, as a step of the game
            // has, also asked what the other paths of the step ask it.
            var shared = GameWorld.DirectionMemo()
            for train in world.trains {
                guard let start = train.position, let execution = train.execution else { continue }
                _ = world.opposingServiceTraversals(for: train, memo: &shared)
                for station in world.stations.map(\.id) {
                    guard let normal = world.path(from: start, toStation: station, length: train.length, memo: &shared.paths) else { continue }
                    let own = world.scheduledBerthPath(train, from: start, target: station, stop: execution.stop, normal: normal, plan: plan,
                                                       berthPenalty: [:], edgePenalty: [:])
                    let together = world.scheduledBerthPath(train, from: start, target: station, stop: execution.stop, normal: normal, plan: plan,
                                                            berthPenalty: [:], edgePenalty: [:], memo: &shared)
                    XCTAssertEqual(together, own, "\(name), train \(train.id) to \(station)")
                    if own != nil { paths += 1 }
                }
            }
        }
        XCTAssertGreaterThan(paths, 0, "no berth path was ever found, so nothing was compared")
    }

    func testADayOfOvertakesRunsToTheSameWorldUnderTheAudit() throws {
        for loopBetween in [false, true] {
            var world = try LocalPassTests.running(loopBetween: loopBetween).world
            var unchecked = world
            for _ in 0..<7_200 { try unchecked.advance(ticks: 1) }
            let (_, audit) = try AnswerAuditTests.audited {
                for _ in 0..<7_200 { try world.advance(ticks: 1) }
            }
            XCTAssertEqual(world, unchecked, "loop between \(loopBetween): the audit changed the world")
            XCTAssertGreaterThan(audit.answersFromAStationsPoints, 0, "loop between \(loopBetween): nothing was asked of a station's points")
            XCTAssertGreaterThan(audit.berthPathsWithTheStepMemo, 0, "loop between \(loopBetween): no berth path was found with the step's memo")
        }
    }
}
