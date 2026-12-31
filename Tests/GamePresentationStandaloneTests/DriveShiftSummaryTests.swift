import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1313: exercise the same timetable and command log as a
/// single-stop drive, including the gap between player and timetable.
@MainActor
final class DriveShiftSummaryTests: XCTestCase {
    private func makeSession() throws -> GameSession {
        let start = try makeWorld(width: 262_144, height: 32_768, balance: 1_000_000_000, speed: .x1)
        let stops = (0..<4).map { PlanPoint(x: 8_192 + Int64($0) * 64_000, y: 8_192) }
        var world = try LineBuilder.line(through: stops, in: start)
        world.setRealisticOperation(true)
        world.setEconomyMode(.management)
        let session = GameSession(world: world)
        session.setMap3DOpen(true)
        session.followTrain(try XCTUnwrap(world.trains.first).id)
        return session
    }

    private func settlements(_ session: GameSession) -> [CommandLog.Entry] {
        session.commandLog.entries.filter {
            if case .command(.edit(.settleDrivenRun)) = $0.action { return true }
            return false
        }
    }

    private func waitForDeparture(_ stop: Int, in session: GameSession) throws {
        let id = try XCTUnwrap(session.followedTrainID)
        for _ in 0..<120 {
            if case .travellingToStop(stop, _)? = session.world.train(id: id)?.execution { return }
            session.advance(ticks: 50)
            session.stepManualDrive(at: nil)
        }
        XCTFail("The train never left for stop \(stop)")
    }

    /// Simulate four frames per game second at 1×. Only the origin of
    /// the map clock varies between the two sessions.
    private func drive(_ session: GameSession, from origin: Double = 0) {
        session.stepManualDrive(at: origin)
        for frame in 1...2_400 {
            if frame.isMultiple(of: 4) { session.advance(ticks: 10) }
            session.stepManualDrive(at: origin + Double(frame) / 4)
            if session.manualDrivePhase == .over { return }
        }
        XCTFail("The drive did not finish")
    }

    func testThreeStopsIssueExactlyTheSameSettlementsAsSeparateDrives() throws {
        let shift = try makeSession()
        let singles = try makeSession()
        shift.startManualDrive(assist: true)
        shift.setManualDriveProtection(true)
        for stop in 1...3 {
            try waitForDeparture(stop, in: shift)
            try waitForDeparture(stop, in: singles)
            singles.startManualDrive(assist: true)
            singles.setManualDriveProtection(true)
            XCTAssertEqual(shift.manualDriveHeading?.stop, "S\(stop)")
            XCTAssertEqual(shift.manualDriveRun?.driving?.drive.assists, true)
            XCTAssertEqual(shift.manualDriveRun?.driving?.drive.protects, true)
            XCTAssertFalse(shift.continueManualDrive())
            shift.setManualDriveNotch(.fullPower)
            singles.setManualDriveNotch(.fullPower)
            drive(shift, from: Double(stop) * 10_000)
            drive(singles)
            XCTAssertEqual(shift.manualDriveReading?.result?.outcome, .stopped)
            XCTAssertNotNil(shift.manualDriveSettlement)
            XCTAssertEqual(shift.driveShiftSummary?.legCount, stop)
            XCTAssertEqual(singles.driveShiftSummary?.legCount, 1)
            singles.endManualDrive()
            if stop < 3 {
                XCTAssertTrue(shift.continueManualDrive())
                XCTAssertEqual(shift.manualDrivePhase, .waiting, "do not take over the same departure again")
                XCTAssertNil(shift.manualDriveSettlement)
                XCTAssertNil(shift.manualDriveHeading?.stop)
                XCTAssertFalse(shift.continueManualDrive())
            }
        }
        let log = settlements(shift)
        XCTAssertEqual(log.count, 3)
        XCTAssertFalse(log.contains(where: \.refused))
        XCTAssertEqual(log, settlements(singles))
        XCTAssertEqual(shift.world.driving, singles.world.driving)
        XCTAssertEqual(shift.world.driving?.runs, 3)
        XCTAssertEqual(shift.world.economy.balance, singles.world.economy.balance)
        shift.endManualDrive()
        XCTAssertNil(shift.driveShiftSummary)
    }

    func testSubscoresBucketsAndSignedErrorsComeFromSettledRuns() throws {
        var world = try makeSession().world
        let id = try XCTUnwrap(world.trains.first).id
        let runs = [
            DrivenRun(train: id, outcome: .stopped, offset: -32, lateness: 500, overspeed: 0, usedEmergency: false),
            DrivenRun(train: id, outcome: .stopped, offset: 128, lateness: -20_000, overspeed: 2_000, usedEmergency: true),
            DrivenRun(train: id, outcome: .stopped, offset: -640, lateness: -500, overspeed: 0, usedEmergency: false),
        ]
        var summary = DriveShiftSummary()
        for (index, run) in runs.enumerated() {
            let key = DriveShiftSummary.LegKey(trainID: id, legSequence: index + 1, legStartTick: world.clock.now.seconds)
            let settlement = try world.settleDrivenRun(run)
            summary.record(run, settlement: settlement, for: key)
            summary.record(run, settlement: settlement, for: key)
            try world.advance(ticks: 300)
        }
        XCTAssertEqual(summary.legCount, 3)
        XCTAssertEqual(summary.position, runs.reduce(0) { $0 + $1.marks.position })
        XCTAssertEqual(summary.time, runs.reduce(0) { $0 + $1.marks.time })
        XCTAssertEqual(summary.handling, 46)
        XCTAssertEqual(summary.gradeCounts, [.s: 1, .b: 2])
        XCTAssertEqual(summary.bestStopOffset, -32)
        XCTAssertEqual(summary.worstStopOffset, -640)
        XCTAssertEqual(summary.bestScheduleDelta, 500)
        XCTAssertEqual(summary.worstScheduleDelta, -20_000)
    }

    func testDuplicateCallbacksAfterCooldownDoNotAwardOrSubmitAgain() throws {
        let session = try makeSession()
        session.startManualDrive()
        try waitForDeparture(1, in: session)
        session.finishManualDriveForScreenshot()
        let first = try XCTUnwrap(session.driveShiftSummary)
        let record = try XCTUnwrap(session.world.driving)
        XCTAssertGreaterThan(record.earned, .zero)
        session.advance(ticks: 300)
        XCTAssertGreaterThan(session.world.clock.now.seconds - record.last, DrivenRun.shortestSeconds)
        session.stepManualDrive(at: 500)
        session.finishManualDriveForScreenshot()
        session.stepManualDrive(at: 1_000)
        XCTAssertEqual(session.driveShiftSummary, first)
        XCTAssertEqual(session.world.driving, record)
        XCTAssertEqual(settlements(session).count, 1)
        XCTAssertEqual(session.manualDrivePhase, .over, "no automatic continuation")
    }

    func testOvershootCountsOnceAndClosesTheShiftWithoutAStopRecord() throws {
        let session = try makeSession()
        session.startManualDrive()
        try waitForDeparture(1, in: session)
        session.setManualDriveNotch(.fullPower)
        drive(session)
        session.finishManualDriveForScreenshot()
        XCTAssertEqual(session.manualDriveReading?.result?.outcome, .passed)
        XCTAssertFalse(session.continueManualDrive())
        let summary = try XCTUnwrap(session.driveShiftSummary)
        XCTAssertEqual(summary.legCount, 1)
        XCTAssertEqual(summary.gradeCounts, [.d: 1])
        XCTAssertEqual(summary.position + summary.time + summary.handling, 0)
        XCTAssertNil(summary.bestStopOffset)
        XCTAssertNil(summary.worstScheduleDelta)
        XCTAssertEqual(session.world.driving?.earned, .zero)
        XCTAssertEqual(settlements(session).count, 1)
    }

    func testTimeoutPreventsContinuation() throws {
        let session = try makeSession()
        session.startManualDrive()
        try waitForDeparture(1, in: session)
        session.setManualDriveNotch(.fullBrake)
        drive(session)
        XCTAssertEqual(session.manualDriveReading?.result?.outcome, .timedOut)
        XCTAssertFalse(session.continueManualDrive())
        XCTAssertEqual(session.driveShiftSummary?.gradeCounts, [.d: 1])
        XCTAssertEqual(settlements(session).count, 1)
    }

    func testCannotContinueWhenTooCloseToTheFinalStop() throws {
        let session = try makeSession()
        session.startManualDrive()
        try waitForDeparture(1, in: session)
        session.finishManualDriveForScreenshot()
        let id = try XCTUnwrap(session.followedTrainID)
        let last = try XCTUnwrap(session.world.train(id: id)?.timetable.indices.last)
        for stop in 2...last { try waitForDeparture(stop, in: session) }
        XCTAssertTrue(session.canContinueManualDrive)
        let run = try XCTUnwrap(session.world.train(id: id)?.times?.run)
        session.advance(ticks: Int(run.end.seconds - session.world.clock.now.seconds - 1) * 10)
        XCTAssertEqual(session.world.train(id: id)?.execution, .travellingToStop(last))
        XCTAssertFalse(session.continueManualDrive())
        XCTAssertEqual(session.manualDrivePhase, .over)
        XCTAssertEqual(session.driveShiftSummary?.legCount, 1)
    }

    func testRefusalLeavesPriorLegAloneAndNeverRetries() throws {
        let session = try makeSession()
        session.startManualDrive()
        try waitForDeparture(1, in: session)
        session.finishManualDriveForScreenshot()
        let first = try XCTUnwrap(session.driveShiftSummary)
        let stopped = try XCTUnwrap(session.stepManualDrive(at: nil))
        XCTAssertTrue(session.continueManualDrive())
        XCTAssertEqual(session.stepManualDrive(at: nil)?.metres, stopped.metres)
        XCTAssertEqual(session.manualDriveLiveSpeedKMH, 0)
        XCTAssertEqual(session.manualDriveSound?.kmh, 0)
        try waitForDeparture(2, in: session)
        // A separate settlement uses the world's 20-second window.
        let id = try XCTUnwrap(session.followedTrainID)
        let other = DrivenRun(train: id, outcome: .passed, offset: 4_000, lateness: 0, overspeed: 0, usedEmergency: false)
        try session.performCommand(.edit(.settleDrivenRun(other)))
        session.finishManualDriveForScreenshot()
        XCTAssertNil(session.manualDriveSettlement)
        XCTAssertEqual(session.manualDriveReading?.result?.outcome, .stopped)
        XCTAssertFalse(session.canContinueManualDrive)
        session.advance(ticks: 300)
        session.stepManualDrive(at: nil)
        XCTAssertFalse(session.continueManualDrive())
        XCTAssertEqual(session.driveShiftSummary, first)
        XCTAssertEqual(settlements(session).map(\.refused), [false, false, true])
    }

    func testUnfollowTrainSwitchAndLineChangeDiscardTheShift() throws {
        let session = try makeSession()
        let id = try XCTUnwrap(session.followedTrainID)
        session.startManualDrive()
        try waitForDeparture(1, in: session)
        session.finishManualDriveForScreenshot()
        XCTAssertTrue(session.continueManualDrive())
        session.stopFollowingTrain()
        XCTAssertNil(session.driveShiftSummary)
        session.followTrain(id)
        session.startManualDrive()
        XCTAssertEqual(session.driveShiftSummary?.legCount, 0)
        let other = try session.world.purchaseTrain(named: "Other").id
        let edge = try XCTUnwrap(session.world.network.edges.last).id
        try session.world.placeTrain(other, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 4_096))
        session.followTrain(other)
        XCTAssertNil(session.driveShiftSummary)
        session.followTrain(id)
        session.startManualDrive()
        session.unassignTrain(id)
        XCTAssertNotNil(session.world.train(id: id)?.execution, "the train keeps its timetable")
        session.stepManualDrive(at: nil)
        XCTAssertNil(session.manualDriveRun)
        XCTAssertNil(session.driveShiftSummary)
        XCTAssertEqual(settlements(session).count, 1)
    }

    func testLoadingKeepsTheCompanyRecordAndStartsWithNoShift() throws {
        let session = try makeSession()
        session.startManualDrive()
        try waitForDeparture(1, in: session)
        session.finishManualDriveForScreenshot()
        XCTAssertTrue(session.continueManualDrive())
        let data = try JSONEncoder().encode(SavedGame(world: session.world))
        let loaded = GameSession(world: try JSONDecoder().decode(SavedGame.self, from: data).world)
        XCTAssertNil(loaded.driveShiftSummary)
        XCTAssertFalse(loaded.continueManualDrive())
        XCTAssertEqual(loaded.world.driving?.runs, 1)
        loaded.followTrain(try XCTUnwrap(session.followedTrainID))
        loaded.startManualDrive()
        XCTAssertEqual(loaded.driveShiftSummary?.legCount, 0)
        XCTAssertTrue(settlements(loaded).isEmpty)
    }
}
