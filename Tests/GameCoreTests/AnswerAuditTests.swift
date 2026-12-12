import Foundation
import XCTest
@testable import GameCore

/// Decision 878 (TICK-REAL): a run's trip, a line's plans, the trains in
/// the way and the due runs that cannot leave are given again from a memo
/// rather than worked out each time they are asked. Here every answer
/// given again is checked against working it out again (the game never
/// pays for the check, ``GameWorld/AnswerAudit``), over the recorded
/// command streams, and the streams still replay to their states.
/// `SavedWorldTickReportTests` makes the same check over a saved game
/// with `SAVED_WORLD_AUDIT=1`.
final class AnswerAuditTests: XCTestCase {
    /// Runs `body` with every answer given again checked, and returns how
    /// many were.
    static func audited<Result>(_ body: () throws -> Result) rethrows -> (result: Result, audit: GameWorld.AnswerAudit) {
        let audit = GameWorld.AnswerAudit()
        let result = try GameWorld.$answerAudit.withValue(audit, operation: body)
        return (result, audit)
    }

    func testEveryRecordedStreamReplaysWithTheAnswersItWouldWorkOut() throws {
        var checked = 0
        for url in try ReplayFixture.urls() {
            let name = url.lastPathComponent
            let fixture = try JSONDecoder().decode(ReplayFixture.self, from: Data(contentsOf: url))
            let operations = try fixture.commands.map { try XCTUnwrap($0.operation, name) }
            let start = try fixture.startWorld()
            let (replayed, audit) = Self.audited {
                ReplayFixture.checksums(from: start, applying: operations, every: fixture.interval) { index, problem in
                    XCTFail("\(name): command \(index): \(problem)")
                }
            }
            XCTAssertEqual(replayed, fixture.checksums, name)
            checked += audit.checked
        }
        XCTAssertGreaterThan(checked, 0, "no stream was ever given an answer again, so nothing was checked")
    }

    /// Decision 1306 (GAMECORE-TICK-PERF): a line's runs found from their
    /// index, its due runs given again within a second, an idle step's
    /// questions asked of one memo and a ring's pull-out answers kept are
    /// each checked against the old way (going through every run, a memo
    /// for each train, paths searched for from nothing) every time they
    /// are given, and each kind is given: over 26 hours of a line with 400
    /// runs and two depots under traffic control (`LineRunIndexTests`),
    /// and two days of the double ring with its depot (the save of version
    /// 80, `RingRunsTests`). The days played with every answer checked end
    /// in the worlds played without.
    func testEveryAnswerOfTheRunsIndexIsCheckedAndEachKindIsGiven() throws {
        func played(_ start: GameWorld, minutes: Int) throws -> GameWorld {
            var world = start
            for _ in 0..<minutes {
                try world.advance(ticks: 1)
                _ = world.deadlockedTrains()
            }
            return world
        }
        let busy = try LineRunIndexTests.world()
        let (busyDay, busyAudit) = try Self.audited { try played(busy, minutes: 26 * 60) }
        XCTAssertTrue(busyDay == (try played(busy, minutes: 26 * 60)), "the day with every answer checked is not the day without")
        XCTAssertGreaterThan(busyAudit.dueRunsFromTheIndex, 0, "no due runs were found from the index")
        XCTAssertGreaterThan(busyAudit.dueRunsKept, 0, "no due runs were given again from a memo")
        XCTAssertGreaterThan(busyAudit.runChangesFromTheIndex, 0, "no next run change was found from the index")
        XCTAssertGreaterThan(busyAudit.pendingStartsFromTheIndex, 0, "no runs still to leave a stop were found from the index")
        XCTAssertGreaterThan(busyAudit.fitsChecked, 0, "whether a run fits a day was never checked")
        XCTAssertGreaterThan(busyAudit.runQuestionsOfOneMemo, 0, "no idle step asked a line's runs of one memo")

        // The day two trains keep up with, in one call: the idle stretches
        // are skipped to the seconds the index finds.
        let flowing = try LineRunIndexTests.flowingWorld()
        let (flowingDay, flowingAudit) = try Self.audited { () -> GameWorld in
            var world = flowing
            try world.advance(ticks: 26 * 60)
            return world
        }
        XCTAssertTrue(flowingDay == (try played(flowing, minutes: 26 * 60)), "the day in one call with every answer checked is not the day a minute at a time without")
        XCTAssertGreaterThan(flowingAudit.dueRunsFromTheIndex, 0)
        XCTAssertGreaterThan(flowingAudit.runChangesFromTheIndex, 0, "no idle stretch asked the index for the next run change")
        XCTAssertGreaterThan(flowingAudit.pendingStartsFromTheIndex, 0)
        XCTAssertGreaterThan(flowingAudit.runQuestionsOfOneMemo, 0)

        let ring = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: SavedGameTests.fixtures.appendingPathComponent("v80-ring-runs.json"))).world
        let (ringDays, ringAudit) = try Self.audited { try played(ring, minutes: 48 * 60) }
        XCTAssertTrue(ringDays == (try played(ring, minutes: 48 * 60)), "the ring's days with every answer checked are not the days without")
        XCTAssertGreaterThan(ringAudit.ringBerthsKept, 0, "no ring's facing berths were given again from a memo")
        XCTAssertGreaterThan(ringAudit.ringWaysWithTheStepPaths, 0, "no ring's pull-out way was found with the step's paths")
        XCTAssertGreaterThan(ringAudit.pendingStartsFromTheIndex, 0)
    }
}
