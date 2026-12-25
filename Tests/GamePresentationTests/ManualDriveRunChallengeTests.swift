@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1885: a whole trip driven by hand (`RunChallengeSession`) and
/// what it came to (`RunChallengeScorecard`).
final class ManualDriveRunChallengeTests: XCTestCase {
    private let train = ManualDrive.Train(.standard)
    private let id = TrainID(rawValue: 7)

    private func calls(_ count: Int) -> [RunChallengeSession.Call] {
        (1...count).map { .init(station: StationID(rawValue: $0), stop: $0) }
    }

    private func trip(_ count: Int) throws -> RunChallengeSession {
        try XCTUnwrap(RunChallengeSession(train: id, calls: calls(count)))
    }

    private func leg(
        _ metres: Double, scheduled: Double = 1_000, limits: [ManualDrive.Limit] = [], rail: ManualDrive.Rail = .dry,
        assists: Bool = false, protects: Bool = true
    ) -> ManualDrive {
        ManualDrive(train: train, course: .init(stop: metres, limits: limits, scheduled: scheduled, rail: rail), assists: assists, protects: protects)
    }

    /// What a careful driver does now: power to just under the limit, the
    /// timetable's brake when it is due, then as much brake as stops the
    /// head on the point.
    private func careful(_ drive: ManualDrive) -> ManualDrive.Notch {
        let braking = drive.train.braking
        let due = drive.speed * drive.speed / (2 * braking * 0.8) + drive.speed * 1.5
        if drive.notch.step >= 0, drive.remaining > due {
            return drive.speed < drive.limit(at: drive.distance) - 1 ? .fullPower : .neutral
        }
        guard drive.speed > 0.15 else { return drive.notch }
        let wanted = drive.speed * drive.speed / (2 * max(drive.remaining, 0.05))
        return ManualDrive.Notch(step: -min(max(Int((wanted / braking * Double(ManualDrive.timetableBrakeStep)).rounded(.up)), 1), 6))
    }

    /// Drives `session`'s run to its end by `handle`, a step at a time,
    /// and gives back where the handle was moved.
    @discardableResult
    private func run(_ session: inout RunChallengeSession, handle: (ManualDrive) -> ManualDrive.Notch) -> [(step: Int, notch: ManualDrive.Notch)] {
        var moved: [(step: Int, notch: ManualDrive.Notch)] = []
        for _ in 0..<200_000 {
            guard session.phase == .driving, let drive = session.drive else { return moved }
            let notch = handle(drive)
            if notch != drive.notch {
                session.set(notch)
                moved.append((session.steps, notch))
            }
            session.advance(seconds: ManualDrive.stepSeconds)
        }
        XCTFail("The run did not end")
        return moved
    }

    /// How long the careful driver takes over `metres`.
    private func carefulSeconds(_ metres: Double) throws -> Double {
        var alone = try trip(1)
        alone.depart(leg(metres))
        run(&alone, handle: careful)
        return try XCTUnwrap(alone.drive).elapsed
    }

    // MARK: The grade

    func testATripDrivenWellAtEveryStopIsAnS() throws {
        var session = try trip(3)
        for (index, metres) in [1_500.0, 2_400, 1_800].enumerated() {
            XCTAssertEqual(session.phase, .waiting)
            XCTAssertEqual(session.next, session.calls[index])
            XCTAssertNil(session.scorecard.grade, "no grade before the end")
            XCTAssertTrue(session.depart(leg(metres, scheduled: try carefulSeconds(metres) + 2)))
            XCTAssertEqual(session.reading.number, index + 1)
            run(&session, handle: careful)
        }
        XCTAssertEqual(session.phase, .over)
        XCTAssertEqual(session.end, .completed)
        XCTAssertNil(session.next)
        let card = session.scorecard
        XCTAssertEqual(card.stops.map(\.call), session.calls)
        XCTAssertEqual(card.stops.map(\.accuracy), [.perfect, .perfect, .perfect])
        XCTAssertEqual(card.stops.map(\.punctuality), [.onTime, .onTime, .onTime])
        XCTAssertEqual(card.stops.map(\.latenessSeconds), [-2, -2, -2])
        XCTAssertEqual(card.stops.map(\.score), [100, 100, 100])
        XCTAssertEqual(card.protections + card.overspeeds + card.slips + card.harshStops, 0)
        XCTAssertEqual(card.limits, [])
        XCTAssertEqual(card.grade, .s)
        XCTAssertFalse(session.depart(leg(1_000)), "nothing after the last call")
    }

    func testSpeedingIntoATSPCostsMarksAndTheS() throws {
        let metres = 2_000.0, slow = ManualDrive.Limit(start: 0, end: 1_200, speed: 45 / 3.6)
        var session = try trip(1)
        session.depart(leg(metres, limits: [slow]))
        // Full power whatever the limit, then a careful stop.
        run(&session) { $0.distance < 1_200 ? .fullPower : careful($0) }
        let stop = try XCTUnwrap(session.stops.first)
        XCTAssertGreaterThan(stop.events.protections, 0)
        XCTAssertGreaterThan(stop.events.overspeeds, 0)
        XCTAssertEqual(stop.events.hardBrakes, 0, "ATS-P's brake is not the player's")
        XCTAssertGreaterThanOrEqual(stop.deduction, stop.events.protections * RunChallengeStop.protectionCost)
        XCTAssertEqual(stop.score, max(0, stop.marks.total - stop.deduction))
        XCTAssertLessThan(stop.marks.handling, DrivenRun.handlingMarks, "the seconds over the limit are in the world's marks")
        XCTAssertEqual(session.scorecard.limits, [.protection])

        // One time is enough to lose the S, over any number of good stops.
        let good = RunChallengeStop(call: session.calls[0], run: result(), events: .init())
        let many = RunChallengeScorecard(train: id, planned: 100, stops: Array(repeating: good, count: 99) + [stop], end: .completed)
        XCTAssertGreaterThanOrEqual(many.score, 95)
        XCTAssertEqual(many.grade, .a)
    }

    func testRunningPastAStopMissesItAndTheTripGoesOn() throws {
        var session = try trip(2)
        session.depart(leg(1_000, protects: false))
        run(&session) { _ in .fullPower }
        let missed = try XCTUnwrap(session.stops.first)
        XCTAssertEqual(missed.run?.outcome, .passed)
        XCTAssertEqual(missed.accuracy, .missed)
        XCTAssertEqual(missed.punctuality, .missed)
        XCTAssertNil(missed.offsetCentimetres)
        XCTAssertNil(missed.latenessSeconds)
        XCTAssertEqual(missed.score, 0)
        XCTAssertEqual(session.phase, .waiting, "the next stop can still be driven to")
        XCTAssertTrue(session.depart(leg(1_500, scheduled: try carefulSeconds(1_500))))
        run(&session, handle: careful)
        let card = session.scorecard
        XCTAssertEqual(card.stops.last?.score, 100)
        XCTAssertEqual(card.score, 50)
        XCTAssertEqual(card.missedStops, 1)
        XCTAssertEqual(card.limits, [.missedStop, .unprotected])
        XCTAssertEqual(card.grade, .c)

        // However good the rest.
        let good = RunChallengeStop(call: session.calls[0], run: result(), events: .init())
        let many = RunChallengeScorecard(train: id, planned: 100, stops: Array(repeating: good, count: 99) + [missed], end: .completed)
        XCTAssertEqual(many.score, 99)
        XCTAssertEqual(many.grade, .c)
    }

    func testOnAWetRailAHardHandIsCountedAndAGentleOneIsNot() throws {
        func drive(on rail: ManualDrive.Rail, hard: Bool) throws -> RunChallengeStop {
            var session = try trip(1)
            session.depart(leg(1_500, rail: rail))
            run(&session) { drive in
                if hard { return drive.remaining > 500 ? .fullPower : drive.remaining > 420 ? .fullBrake : careful(drive) }
                // Power and brake within what snow leaves of the grip.
                let braking = drive.train.braking * 0.5
                if drive.notch.step >= 0, drive.remaining > drive.speed * drive.speed / (2 * braking) + drive.speed * 2 {
                    return ManualDrive.Notch(step: 3)
                }
                let wanted = drive.speed * drive.speed / (2 * max(drive.remaining, 0.05)) / drive.train.braking * 5
                return drive.speed > 0.15 ? ManualDrive.Notch(step: -min(max(Int(wanted.rounded(.up)), 1), 4)) : drive.notch
            }
            return try XCTUnwrap(session.stops.first)
        }
        let dry = try drive(on: .dry, hard: true)
        XCTAssertEqual(dry.events.spins + dry.events.slides, 0)
        XCTAssertEqual(dry.events.hardBrakes, 1)
        let snow = try drive(on: .snow, hard: true)
        XCTAssertGreaterThan(snow.events.spins, 0)
        XCTAssertGreaterThan(snow.events.slides, 0)
        XCTAssertGreaterThanOrEqual(snow.deduction, (snow.events.spins + snow.events.slides) * RunChallengeStop.slipCost)
        let gentle = try drive(on: .snow, hard: false)
        XCTAssertEqual(gentle.run?.outcome, .stopped)
        XCTAssertEqual(gentle.deduction, 0)
    }

    func testAHardBrakeIsCountedEachTimeItComesOnAndTheEmergencyBrakeApart() throws {
        var session = try trip(1)
        session.depart(ManualDrive(train: train, course: .init(stop: 8_000, scheduled: 1_000), speed: 25, protects: true))
        func hold(_ notch: ManualDrive.Notch, _ seconds: Double) {
            session.set(notch)
            session.advance(seconds: seconds)
        }
        hold(ManualDrive.Notch(step: -6), 3)
        XCTAssertEqual(session.events.harshStops, 0, "step 6 is not a hard brake")
        hold(.fullBrake, 3)
        XCTAssertEqual(session.events.hardBrakes, 1)
        hold(ManualDrive.Notch(step: -6), 1)
        hold(.fullBrake, 1)
        XCTAssertEqual(session.events.hardBrakes, 1, "not eased between")
        hold(.fullPower, 4)
        hold(.fullBrake, 2)
        XCTAssertEqual(session.events.hardBrakes, 2)
        hold(.fullPower, 4)
        hold(.emergency, 1)
        hold(.fullBrake, 0.5)
        XCTAssertEqual(session.events.emergencies, 1)
        XCTAssertEqual(session.events.hardBrakes, 2, "easing off the emergency brake is no brake of its own")
        XCTAssertEqual(session.events.harshStops, 3)
        XCTAssertEqual(session.events.protections, 0)
    }

    // MARK: One stop's row

    private func result(
        offset: Int64 = 0, lateness: Int64 = 0, overspeed: Int64 = 0, emergency: Bool = false, assisted: Bool = false,
        outcome: DrivenRun.Outcome = .stopped
    ) -> DrivenRun {
        DrivenRun(train: id, outcome: outcome, offset: offset, lateness: lateness, overspeed: overspeed, usedEmergency: emergency, assisted: assisted)
    }

    func testARowSaysHowNearAndHowLate() {
        func row(_ run: DrivenRun) -> RunChallengeStop { RunChallengeStop(call: calls(1)[0], run: run, events: .init()) }
        // 64 world units a metre.
        let offsets: [(Int64, RunChallengeStop.Accuracy, Int)] = [
            (0, .perfect, 0), (32, .perfect, 50), (-32, .perfect, -50), (33, .good, 52), (128, .good, 200), (-128, .good, -200),
            (129, .overrun, 202), (-129, .underrun, -202),
        ]
        for (offset, accuracy, centimetres) in offsets {
            XCTAssertEqual(row(result(offset: offset)).accuracy, accuracy, "\(offset)")
            XCTAssertEqual(row(result(offset: offset)).offsetCentimetres, centimetres, "\(offset)")
        }
        let times: [(Int64, RunChallengeStop.Punctuality, Int)] = [
            (5_000, .onTime, 5), (-5_000, .onTime, -5), (5_001, .late, 5), (-5_600, .early, -6), (90_000, .late, 90),
        ]
        for (lateness, punctuality, seconds) in times {
            XCTAssertEqual(row(result(lateness: lateness)).punctuality, punctuality, "\(lateness)")
            XCTAssertEqual(row(result(lateness: lateness)).latenessSeconds, seconds, "\(lateness)")
        }
        let run = result(offset: 700, lateness: 20_000, overspeed: 3_000, emergency: true)
        XCTAssertEqual(row(run).marks, run.marks, "the world's own marks")
        XCTAssertEqual(row(run).score, run.marks.total)
        XCTAssertEqual(row(result()).score, 100)
        XCTAssertEqual(row(result(assisted: true)).score, DrivenRun.assistedBonusMarks, "no more than it is paid as")
        XCTAssertEqual(row(result(outcome: .timedOut)).accuracy, .missed)
    }

    func testTheGradeFollowsTheWorldsBandsAndIsNeverUnderCForATripDrivenToItsEnd() {
        func grade(lateness: Int64, end: RunChallengeSession.End? = .completed) -> DrivenRun.Grade? {
            // The time alone takes up to 30 marks, the position 50.
            let stop = RunChallengeStop(call: calls(1)[0], run: result(offset: lateness > 60_000 ? 800 : 0, lateness: lateness), events: .init())
            return RunChallengeScorecard(train: id, planned: 1, stops: [stop], end: end).grade
        }
        XCTAssertEqual(grade(lateness: 0), .s)
        XCTAssertEqual(grade(lateness: 25_000), .a)
        XCTAssertEqual(grade(lateness: 60_000), .b)
        XCTAssertEqual(grade(lateness: 61_000), .c)
        XCTAssertNil(grade(lateness: 0, end: nil))
        XCTAssertNil(grade(lateness: 0, end: .abandoned))
        XCTAssertNil(grade(lateness: 0, end: .handedBack))
    }

    // MARK: The edges

    func testATripCallsSomewhere() throws {
        XCTAssertNil(RunChallengeSession(train: id, calls: []))
        var session = try trip(1)
        XCTAssertEqual(session.reading.count, 1)
        XCTAssertEqual(session.scorecard.score, 0)
        // Nothing to drive yet.
        session.set(.fullPower)
        session.advance(seconds: 5)
        XCTAssertEqual(session.steps, 0)
        XCTAssertTrue(session.depart(leg(1_200, scheduled: try carefulSeconds(1_200))))
        XCTAssertFalse(session.depart(leg(1_200)), "one run at a time")
        session.advance(seconds: .nan)
        session.advance(seconds: -1)
        XCTAssertEqual(session.steps, 0)
        run(&session, handle: careful)
        XCTAssertEqual(session.end, .completed)
        XCTAssertEqual(session.scorecard.grade, .s)
        XCTAssertEqual(session.reading.number, 1)
        XCTAssertEqual(session.reading.last, session.stops.last)
    }

    func testGivenUpItKeepsTheStopsMadeAndNothingMoreHappens() throws {
        for how in [RunChallengeSession.End.abandoned, .handedBack] {
            var session = try trip(3)
            session.depart(leg(1_200))
            run(&session, handle: careful)
            session.depart(leg(1_200))
            session.set(.fullPower)
            session.advance(seconds: 4)
            if how == .abandoned { session.abandon() } else { session.handBack() }
            XCTAssertEqual(session.phase, .over)
            XCTAssertEqual(session.end, how)
            XCTAssertNil(session.drive)
            XCTAssertNil(session.next)
            XCTAssertEqual(session.stops.count, 1, "the run given up is not marked")
            XCTAssertNil(session.scorecard.grade)
            let after = session
            session.set(.fullPower)
            session.advance(seconds: 5)
            session.abandon()
            session.handBack()
            XCTAssertFalse(session.depart(leg(1_200)))
            XCTAssertEqual(session, after)
        }
    }

    // MARK: The same again

    func testTheSameHandleGivesTheSameTripWhateverTheFrames() throws {
        let legs = [
            leg(1_500, scheduled: 100, limits: [.init(start: 300, end: 900, speed: 60 / 3.6)], rail: .storm),
            leg(2_200, scheduled: 140),
        ]
        var first = try trip(2)
        var moves: [[(step: Int, notch: ManualDrive.Notch)]] = []
        for leg in legs {
            first.depart(leg)
            moves.append(run(&first) { $0.distance < 700 ? .fullPower : careful($0) })
        }
        XCTAssertGreaterThan(first.scorecard.slips + first.scorecard.protections, 0, "something to repeat")
        for frame in [ManualDrive.stepSeconds, 1.0 / 60, 1.0 / 120, 0.0071] {
            var again = try trip(2)
            for (leg, moves) in zip(legs, moves) {
                again.depart(leg)
                var left = moves[...]
                while again.phase == .driving {
                    if let move = left.first, move.step == again.steps {
                        again.set(move.notch)
                        left = left.dropFirst()
                    }
                    again.advance(seconds: frame)
                }
                XCTAssertTrue(left.isEmpty)
            }
            XCTAssertEqual(again.stops, first.stops, "\(frame)")
            XCTAssertEqual(again.scorecard, first.scorecard)
            XCTAssertEqual(again.steps, first.steps)
            XCTAssertEqual(again.drive, first.drive)
        }
    }

    // MARK: In a world

    /// Four stations a kilometre apart, one train on their line.
    private func line() throws -> (GameWorld, TrainID) {
        let start = try makeWorld(width: 262_144, height: 32_768, balance: 1_000_000_000, speed: .x1)
        var world = try LineBuilder.line(through: (0..<4).map { PlanPoint(x: 8_192 + Int64($0) * 64_000, y: 8_192) }, in: start)
        world.setRealisticOperation(true)
        return (world, try XCTUnwrap(world.trains.first).id)
    }

    /// Runs `world` on until its train travels to stop `stop`.
    private func leave(for stop: Int, _ train: TrainID, in world: inout GameWorld) throws {
        for _ in 0..<20_000 {
            if case .travellingToStop(stop, _)? = world.train(id: train)?.execution { return }
            try world.advance(ticks: 10)
        }
        XCTFail("The train never left for stop \(stop)")
    }

    func testARealTripIsDrivenStopByStopAndTheWorldNeverKnows() throws {
        var (world, train) = try line()
        try leave(for: 1, train, in: &world)
        var plain = world
        var session = try XCTUnwrap(RunChallengeSession(train: train, in: world))
        XCTAssertEqual(session.calls.map(\.stop), [1, 2, 3], "to where it turns round")
        XCTAssertEqual(session.calls.map(\.station), try XCTUnwrap(world.train(id: train)).timetable[1...3].map(\.station))
        XCTAssertEqual(RunChallengeSession(train: train, in: world, most: 2)?.calls.count, 2)
        for stop in 1...3 {
            try leave(for: stop, train, in: &world)
            try leave(for: stop, train, in: &plain)
            let taken = try XCTUnwrap(session.takeOver(in: world))
            XCTAssertNil(session.takeOver(in: world), "taken over once")
            XCTAssertEqual(session.drive?.course.stop, taken.track.stopMetres)
            XCTAssertEqual(session.drive?.protects, true)
            run(&session, handle: careful)
            XCTAssertEqual(session.stops.last?.run?.outcome, .stopped)
            XCTAssertEqual(session.stops.last?.accuracy, .perfect)
            if stop < 3 { XCTAssertNil(session.takeOver(in: world), "not the same departure again") }
        }
        XCTAssertEqual(session.end, .completed)
        XCTAssertEqual(session.scorecard.missedStops, 0)
        XCTAssertNotNil(session.scorecard.grade)
        XCTAssertEqual(world, plain, "nothing of it reached the world")
        XCTAssertNil(world.driving)
    }

    func testCallsTheTimetablesTrainWentOnFromAreMissed() throws {
        var (world, train) = try line()
        try leave(for: 1, train, in: &world)
        var session = try XCTUnwrap(RunChallengeSession(train: train, in: world))
        var late = session
        try leave(for: 2, train, in: &world)
        XCTAssertNotNil(session.takeOver(in: world))
        XCTAssertEqual(session.stops.map(\.accuracy), [.missed])
        XCTAssertNil(session.stops.first?.run)
        XCTAssertEqual(session.next?.stop, 2)
        run(&session, handle: careful)
        XCTAssertEqual(session.stops.map(\.isMissed), [true, false])

        // Gone to the end of the trip and turned back: all of it missed.
        try leave(for: 3, train, in: &world)
        for _ in 0..<2_000 where world.train(id: train)?.execution == .travellingToStop(3) { try world.advance(ticks: 10) }
        XCTAssertNil(late.takeOver(in: world))
        XCTAssertEqual(late.end, .completed)
        XCTAssertEqual(late.scorecard.missedStops, 3)
        XCTAssertEqual(late.scorecard.grade, .c)
    }

    func testHandedBackMidRunTheWorldGoesOnAsIfNobodyHadDriven() throws {
        var (world, train) = try line()
        try leave(for: 1, train, in: &world)
        var plain = world
        var session = try XCTUnwrap(RunChallengeSession(train: train, in: world))
        session.takeOver(in: world)
        session.set(.fullPower)
        for _ in 0..<20 {
            session.advance(seconds: 1)
            try world.advance(ticks: 10)
            try plain.advance(ticks: 10)
        }
        XCTAssertEqual(session.phase, .driving)
        session.handBack()
        XCTAssertNil(session.takeOver(in: world))
        try world.advance(ticks: 5_000)
        try plain.advance(ticks: 5_000)
        XCTAssertEqual(world, plain)
        XCTAssertEqual(session.end, .handedBack)
    }

    func testATrainThatIsGoneIsHandedBackAndOneWithNoCallsHasNoTrip() throws {
        var (world, train) = try line()
        try leave(for: 1, train, in: &world)
        XCTAssertNil(RunChallengeSession(train: TrainID(rawValue: 999), in: world))
        XCTAssertNil(RunChallengeSession(train: train, in: world, most: 0))
        var session = try XCTUnwrap(RunChallengeSession(train: train, in: world))
        XCTAssertNil(session.takeOver(in: try makeWorld()))
        XCTAssertEqual(session.end, .handedBack)
    }
}
