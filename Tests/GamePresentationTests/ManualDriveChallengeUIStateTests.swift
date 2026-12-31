@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1915: the trip challenge's screens (`ManualDriveChallengeUIState`):
/// the trips on offer, the figures on the way and the card at the end, and
/// how the session leads from one to the next.
@MainActor
final class ManualDriveChallengeUIStateTests: XCTestCase {
    private let suite = "ManualDriveChallengeUIStateTests"

    override func setUp() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        GameSession.manualDriveChallengeDefaults = defaults
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        GameSession.manualDriveChallengeDefaults = .standard
    }

    // MARK: Helpers

    /// `stations` stations a kilometre apart, one train on their line.
    private func makeSession(stations: Int = 4, spacing: Int64 = 64_000) throws -> GameSession {
        let start = try makeWorld(width: 262_144 * 2, height: 32_768, balance: 1_000_000_000, speed: .x1)
        var world = try LineBuilder.line(through: (0..<stations).map { PlanPoint(x: 8_192 + Int64($0) * spacing, y: 8_192) }, in: start)
        world.setRealisticOperation(true)
        // Its timetable begins with the clock: it stands at its first stop.
        for _ in 0..<200 where world.trains.first?.execution == nil { try world.advance(ticks: 10) }
        guard case .waitingAtStop(0, _)? = world.trains.first?.execution else {
            XCTFail("The train is not at its first stop: \(String(describing: world.trains.first?.execution))")
            throw CancellationError()
        }
        let session = GameSession(world: world)
        session.setMap3DOpen(true)
        session.followTrain(try XCTUnwrap(world.trains.first).id)
        return session
    }

    private func offers(_ session: GameSession, _ length: ManualDriveChallengeLength = .whole) throws -> [ManualDriveChallengeOffer] {
        session.world.manualDriveChallengeOffers(following: try XCTUnwrap(session.followedTrainID), length: length, records: .init())
    }

    /// Opens the list, picks the followed train's trip and starts it.
    private func start(_ session: GameSession, length: ManualDriveChallengeLength = .whole, assist: Bool = true) throws {
        session.openManualDriveChallenges()
        session.setManualDriveChallengeLength(length)
        session.startManualDriveChallenge(try XCTUnwrap(session.manualDriveChallenge?.offers.first), assist: assist)
    }

    /// Runs the game at 1x, four frames a second, until `done`: full power,
    /// the stopping assist and ATS-P doing the braking.
    private func play(_ session: GameSession, seconds: Int = 4_000, frame: ((GameSession) -> Void)? = nil, until done: (GameSession) -> Bool) {
        var now = 0.0
        session.stepManualDrive(at: now)
        for step in 1...(seconds * 4) {
            if done(session) { return }
            if step.isMultiple(of: 4), !session.world.clock.isPaused { session.advance(ticks: 10) }
            now += 0.25
            if session.manualDriveReading?.phase == .driving, session.manualDriveReading?.notch != .fullPower,
               session.manualDriveReading?.isAssisting == false { session.setManualDriveNotch(.fullPower) }
            session.stepManualDrive(at: now)
            frame?(session)
        }
        XCTFail("It did not come to that")
    }

    private func result(
        offset: Int64 = 0, lateness: Int64 = 0, overspeed: Int64 = 0, emergency: Bool = false, assisted: Bool = false,
        outcome: DrivenRun.Outcome = .stopped
    ) -> DrivenRun {
        DrivenRun(train: TrainID(rawValue: 7), outcome: outcome, offset: offset, lateness: lateness, overspeed: overspeed,
                  usedEmergency: emergency, assisted: assisted)
    }

    private func stop(_ run: DrivenRun, _ number: Int = 1) -> RunChallengeStop {
        RunChallengeStop(call: .init(station: StationID(rawValue: number), stop: number), run: run, events: .init())
    }

    private func card(_ stops: [RunChallengeStop], planned: Int? = nil, end: RunChallengeSession.End = .completed) throws -> ManualDriveChallengeCard {
        ManualDriveChallengeCard(
            RunChallengeScorecard(train: TrainID(rawValue: 7), planned: planned ?? stops.count, stops: stops, end: end),
            of: .init(key: "k", line: nil, route: "A → B"), end: end, isBest: false, in: try makeWorld()
        )
    }

    // MARK: The trips on offer

    func testTheFollowedTrainsTripIsOfferedToWhereItTurnsRound() throws {
        let session = try makeSession()
        let trip = try XCTUnwrap(try offers(session).first)
        XCTAssertTrue(trip.isFollowed)
        XCTAssertFalse(trip.isUnderWay, "it stands at its first stop")
        XCTAssertEqual(trip.origin, "S0")
        XCTAssertEqual(trip.stops, ["S1", "S2", "S3"])
        XCTAssertEqual(trip.routeText, "S0 → S3")
        XCTAssertEqual(Double(trip.metres), 3_000, accuracy: 200, "along the track")
        XCTAssertGreaterThan(trip.seconds, 60)
        XCTAssertNil(trip.best)
        XCTAssertEqual(try offers(session, .short).first?.stops.count, 3)

        let long = try makeSession(stations: 6)
        XCTAssertEqual(try offers(long, .short).first?.stops, ["S1", "S2", "S3"])
        XCTAssertEqual(try offers(long, .whole).first?.stops.count, 5)
        XCTAssertNotEqual(try offers(long, .short).first?.trip, try offers(long, .whole).first?.trip, "each length has its own best")
    }

    /// A leg too short to be taken over would be missed whatever the player
    /// did, so no trip runs over one.
    func testATripWithLegsTooShortToTakeOverIsNotOffered() throws {
        // 250 m apart.
        let session = try makeSession(spacing: 16_000)
        XCTAssertEqual(try offers(session), [])
        session.openManualDriveChallenges()
        XCTAssertEqual(session.manualDriveChallenge?.sheet, .trips, "the list says there is none")
        XCTAssertEqual(session.manualDriveChallenge?.offers, [])
    }

    func testARunningTrainIsOfferedFromTheStopItLeft() throws {
        let session = try makeSession()
        play(session) { session in
            guard case .travellingToStop(1, _)? = session.followedTrain?.execution else { return false }
            return session.world.trainSpeedKMH(of: session.followedTrainID!) > 20
        }
        let trip = try XCTUnwrap(try offers(session).first)
        XCTAssertTrue(trip.isUnderWay)
        XCTAssertEqual(trip.origin, "S0")
        XCTAssertEqual(trip.stops, ["S1", "S2", "S3"])
    }

    // MARK: The best results

    func testOnlyABetterResultIsKept() throws {
        let defaults = GameSession.manualDriveChallengeDefaults
        var records = ManualDriveChallengeRecords()
        XCTAssertTrue(records.note(.init(grade: .b, score: 80), for: "a"))
        XCTAssertFalse(records.note(.init(grade: .b, score: 80), for: "a"))
        XCTAssertFalse(records.note(.init(grade: .c, score: 99), for: "a"), "the grade counts first")
        XCTAssertTrue(records.note(.init(grade: .b, score: 81), for: "a"))
        XCTAssertTrue(records.note(.init(grade: .a, score: 70), for: "a"))
        XCTAssertTrue(records.note(.init(grade: .s, score: 95), for: "a"))
        XCTAssertNil(records["b"])
        records.save(to: defaults)
        XCTAssertEqual(ManualDriveChallengeRecords.load(from: defaults), records)
        defaults.set(Data("no".utf8), forKey: ManualDriveChallengeRecords.key)
        XCTAssertEqual(ManualDriveChallengeRecords.load(from: defaults), .init(), "what cannot be read is nothing kept")
    }

    // MARK: The whole of it

    func testAWholeTripRunsFromStopToStopByItselfAndEndsWithItsCard() throws {
        let session = try makeSession()
        session.openManualDriveChallenges()
        XCTAssertTrue(session.world.clock.isPaused, "the game waits while a trip is chosen")
        XCTAssertNil(session.manualDrivePhase)
        session.setManualDriveChallengeLength(.whole)
        let offer = try XCTUnwrap(session.manualDriveChallenge?.offers.first)
        session.startManualDriveChallenge(offer, assist: true)
        XCTAssertFalse(session.world.clock.isPaused)
        XCTAssertEqual(session.manualDriveChallenge?.isRunning, true)
        XCTAssertNil(session.manualDriveChallenge?.sheet)
        XCTAssertEqual(session.manualDrivePhase, .waiting)
        XCTAssertEqual(session.manualDriveChallengeHUD?.numberText, "1/3")
        XCTAssertEqual(session.manualDriveChallengeHUD?.station, "S1")

        // Neither the list again nor the phase "over" before the last stop.
        session.openManualDriveChallenges()
        XCTAssertEqual(session.manualDriveChallenge?.isRunning, true)
        var numbers: [Int] = [], zones: Set<ManualDriveChallengeHUD.Zone> = [], jump = 0.0, last: Double?
        play(session, frame: { session in
            guard let hud = session.manualDriveChallengeHUD else { return }
            XCTAssertNotEqual(session.manualDrivePhase, .over)
            if numbers.last != hud.number { numbers.append(hud.number) }
            zones.insert(hud.zone)
            if hud.isDriving, let metres = session.manualDriveRun?.placement?.metres {
                if let last, metres > last { jump = max(jump, metres - last) }
                last = metres
            } else { last = nil }
        }, until: { $0.manualDriveChallenge?.card != nil })
        XCTAssertEqual(numbers, [1, 2, 3])
        XCTAssertEqual(zones, [.away, .near, .exact])
        XCTAssertLessThan(jump, 40)
        XCTAssertNil(session.manualDriveChallengeHUD)
        XCTAssertEqual(session.manualDrivePhase, .over, "the train is looked at first")
        XCTAssertNil(session.manualDriveChallenge?.sheet)

        let card = try XCTUnwrap(session.manualDriveChallenge?.card)
        XCTAssertEqual(card.rows.map(\.station), ["S1", "S2", "S3"])
        XCTAssertEqual(card.end, .completed)
        XCTAssertEqual(card.route, "S0 → S3")
        XCTAssertNotNil(card.grade)
        XCTAssertTrue(card.isBest)
        XCTAssertEqual(session.world.driving?.runs, 3, "each stop is settled as any other run")
        XCTAssertFalse(session.world.clock.isPaused)
        session.showManualDriveChallengeCard()
        XCTAssertEqual(session.manualDriveChallenge?.sheet, .card)
        XCTAssertTrue(session.world.clock.isPaused)

        // Driven again, the trip has its best on the list.
        session.repeatManualDriveChallenge(assist: true)
        XCTAssertEqual(session.manualDriveChallenge?.isRunning, true)
        XCTAssertEqual(session.manualDriveChallengeHUD?.station, "S2", "the way back")
        XCTAssertFalse(session.world.clock.isPaused)
        XCTAssertEqual(ManualDriveChallengeRecords.load(from: GameSession.manualDriveChallengeDefaults)[offer.trip],
                       .init(grade: try XCTUnwrap(card.grade), score: card.score))
        session.endManualDrive()
        XCTAssertNil(session.manualDriveChallenge)
        XCTAssertNil(session.manualDriveChallengeHUD)
    }

    func testFromTheCardThePlayerDrivesOnFreely() throws {
        let session = try makeSession(stations: 6)
        try start(session, length: .short)
        play(session) { $0.manualDriveChallenge?.card != nil }
        session.showManualDriveChallengeCard()
        session.leaveManualDriveChallengeCard()
        XCTAssertNil(session.manualDriveChallenge)
        XCTAssertFalse(session.world.clock.isPaused)
        XCTAssertEqual(session.manualDrivePhase, .waiting, "for the train to leave S3")
        play(session) { $0.manualDrivePhase == .over }
        XCTAssertNil(session.manualDriveChallenge, "one stop at a time again")
    }

    func testGivingUpAsksFirstAndLeavesTheTrainWithThePlayer() throws {
        let session = try makeSession()
        try start(session)
        play(session) { $0.manualDriveChallengeHUD?.number == 2 && $0.manualDrivePhase == .driving && ($0.manualDriveReading?.speed ?? 0) > 30 }
        session.leaveManualDrive()
        XCTAssertEqual(session.manualDriveChallenge?.asksToGiveUp, true)
        XCTAssertTrue(session.world.clock.isPaused)
        session.keepManualDriveChallenge()
        XCTAssertEqual(session.manualDriveChallenge?.isRunning, true)
        XCTAssertFalse(session.world.clock.isPaused)

        session.leaveManualDrive()
        let speed = session.manualDriveReading?.speed
        session.giveUpManualDriveChallenge()
        let card = try XCTUnwrap(session.manualDriveChallenge?.card)
        XCTAssertEqual(card.end, .abandoned)
        XCTAssertNil(card.grade)
        XCTAssertFalse(card.isBest)
        XCTAssertEqual(card.rows.count, 1)
        XCTAssertEqual(session.manualDriveChallenge?.sheet, .card)
        session.leaveManualDriveChallengeCard()
        XCTAssertEqual(session.manualDrivePhase, .driving)
        XCTAssertEqual(session.manualDriveReading?.speed, speed)
        XCTAssertFalse(session.world.clock.isPaused)
        // And now the button gives the handle back.
        session.leaveManualDrive()
        XCTAssertNil(session.manualDrivePhase)
    }

    func testGivenUpBeforeTheFirstStopThereIsNoCard() throws {
        let session = try makeSession()
        try start(session)
        play(session) { $0.manualDrivePhase == .driving }
        session.leaveManualDrive()
        session.giveUpManualDriveChallenge()
        XCTAssertNil(session.manualDriveChallenge)
        XCTAssertEqual(session.manualDrivePhase, .driving)
        XCTAssertFalse(session.world.clock.isPaused)
    }

    func testAMissedStopGoesOnToTheNext() throws {
        let session = try makeSession()
        try start(session, assist: false)
        play(session) { $0.manualDrivePhase == .driving }
        // Never touched, the train rolls to a stand and runs out of time,
        // while the timetable's goes on.
        var now = 10_000.0
        for step in 1...8_000 where session.manualDriveChallenge?.card == nil {
            if step.isMultiple(of: 4) { session.advance(ticks: 10) }
            now += 0.25
            if session.manualDriveReading?.phase == .driving, session.manualDriveReading?.notch != .neutral { session.setManualDriveNotch(.neutral) }
            session.stepManualDrive(at: now)
        }
        let card = try XCTUnwrap(session.manualDriveChallenge?.card)
        XCTAssertEqual(card.end, .completed)
        XCTAssertEqual(card.rows.count, 3)
        XCTAssertTrue(card.rows.allSatisfy(\.stop.isMissed))
        XCTAssertEqual(card.grade, .c)
        XCTAssertEqual(card.notes(in: .english), ["A stop was missed: no better than C."])
    }

    func testClosingTheListOrTheMapLeavesNothingBehind() throws {
        let session = try makeSession()
        session.openManualDriveChallenges()
        session.closeManualDriveChallenges()
        XCTAssertNil(session.manualDriveChallenge)
        XCTAssertFalse(session.world.clock.isPaused)

        // A pause of the player's own stays.
        session.togglePause()
        session.openManualDriveChallenges()
        session.closeManualDriveChallenges()
        XCTAssertTrue(session.world.clock.isPaused)
        session.togglePause()

        session.openManualDriveChallenges()
        session.endManualDrive()
        XCTAssertNil(session.manualDriveChallenge)
        XCTAssertFalse(session.world.clock.isPaused)
    }

    /// The timetable takes the train back, as when it is sold or goes over
    /// to another line; leaving it oneself shows nothing.
    func testATrainTakenBackShowsTheStopsMadeAndOneLeftDoesNot() throws {
        let session = try makeSession()
        try start(session)
        play(session) { $0.manualDriveChallengeHUD?.number == 2 }
        session.handBackManualDrive()
        XCTAssertNil(session.manualDrivePhase)
        XCTAssertNil(session.manualDriveChallengeHUD)
        XCTAssertEqual(session.manualDriveChallenge?.card?.end, .handedBack)
        XCTAssertEqual(session.manualDriveChallenge?.card?.rows.count, 1)
        XCTAssertEqual(session.manualDriveChallenge?.sheet, .card)
        XCTAssertTrue(session.world.clock.isPaused)
        session.leaveManualDriveChallengeCard()
        XCTAssertNil(session.manualDriveChallenge)
        XCTAssertFalse(session.world.clock.isPaused)

        let left = try makeSession()
        try start(left)
        play(left) { $0.manualDriveChallengeHUD?.number == 2 }
        left.stopFollowingTrain()
        XCTAssertNil(left.manualDrivePhase)
        XCTAssertNil(left.manualDriveChallenge)
        XCTAssertNil(left.manualDriveChallengeHUD)
    }

    /// The heading's button at the last stop brings the card up at once.
    func testTheEndButtonAtTheLastStopShowsTheCard() throws {
        let session = try makeSession()
        try start(session)
        play(session) { $0.manualDriveChallenge?.card != nil }
        XCTAssertNil(session.manualDriveChallenge?.sheet)
        session.leaveManualDrive()
        XCTAssertEqual(session.manualDriveChallenge?.sheet, .card)
        XCTAssertEqual(session.manualDrivePhase, .over)
    }

    // MARK: The figures on the way

    private func hud(at metres: Double, speed: Double = 0, scheduled: Double = 60, limits: [ManualDrive.Limit] = []) throws -> ManualDriveChallengeHUD {
        var trip = try XCTUnwrap(RunChallengeSession(train: TrainID(rawValue: 7), calls: [.init(station: StationID(rawValue: 1), stop: 1)]))
        trip.depart(ManualDrive(train: .init(.standard), course: .init(stop: 2_000, limits: limits, scheduled: scheduled), speed: speed, distance: 2_000 - metres))
        return ManualDriveChallengeHUD(trip: trip, in: try makeWorld())
    }

    func testTheDistanceAndTheZoneAtTheStoppingPoint() throws {
        let rows: [(Double, String, ManualDriveChallengeHUD.Zone)] = [
            (1_243, "1,240 m", .away), (640.4, "640 m", .away), (9.96, "10 m", .away), (8.44, "8.4 m", .away), (5.2, "5.2 m", .away),
            (4.9, "4.9 m", .near), (0.6, "0.6 m", .near), (0.4, "0.4 m", .exact), (-0.4, "0.4 m past", .exact), (-1.2, "1.2 m past", .near),
            (-6, "6.0 m past", .away),
        ]
        for (metres, text, zone) in rows {
            let hud = try hud(at: metres)
            XCTAssertEqual(hud.distanceText(in: .english), text, "\(metres)")
            XCTAssertEqual(hud.zone, zone, "\(metres)")
        }
        XCTAssertEqual(try hud(at: 3).zoneText(in: .traditionalChinese), "停準區 ±5 m")
        XCTAssertNil(try hud(at: 30).zoneText(in: .english))
    }

    func testTheCountdownTurnsIntoHowLateItIs() throws {
        XCTAssertEqual(try hud(at: 900, scheduled: 65).timeText(in: .english), "Due in 1:05")
        XCTAssertEqual(try hud(at: 900, scheduled: 0).timeText(in: .english), "On time")
        XCTAssertEqual(try hud(at: 900, scheduled: -5).timeText(in: .english), "On time")
        XCTAssertFalse(try hud(at: 900, scheduled: -5).isLate)
        XCTAssertEqual(try hud(at: 900, scheduled: -72).timeText(in: .traditionalChinese), "晚 1:12")
        XCTAssertTrue(try hud(at: 900, scheduled: -6).isLate)
        let limited = try hud(at: 900, speed: 25, limits: [.init(start: 0, end: 2_000, speed: 60 / 3.6)])
        XCTAssertEqual(limited.limitText(in: .english), "Limit 60")
        XCTAssertTrue(limited.isOverspeed)
    }

    // MARK: The card

    func testTheLossesOfAStopAddUpToWhatItLost() throws {
        for run in [
            result(), result(overspeed: 3_000), result(emergency: true), result(overspeed: 4_000, emergency: true),
            result(overspeed: 60_000, emergency: true), result(offset: 320, lateness: 30_000, overspeed: 1_000),
        ] {
            let row = ManualDriveChallengeCard.Row(stop(run), station: "A")
            XCTAssertEqual(row.overspeedLoss + row.brakeLoss, DrivenRun.handlingMarks - run.marks.handling, "\(run)")
            XCTAssertGreaterThanOrEqual(row.brakeLoss, 0)
        }
        let card = try card([stop(result(overspeed: 3_000)), stop(result(emergency: true), 2), stop(result(outcome: .passed), 3)])
        XCTAssertEqual(card.loss(.overspeed), 6)
        XCTAssertEqual(card.loss(.brake), 10)
        XCTAssertEqual(card.rows[0].lossText(in: .english), "Over the limit −6")
        XCTAssertEqual(card.rows[1].lossText(in: .traditionalChinese), "急煞 −10")
        XCTAssertNil(card.rows[2].lossText(in: .english), "a stop missed has no marks to take off")
        XCTAssertEqual(card.rows[2].resultText(in: .english), "Missed · 0 points")
    }

    func testTheCardSaysHowNearHowPunctualAndWhyNoBetter() throws {
        let card = try card([
            stop(result(offset: -20)), stop(result(offset: 64, lateness: 4_000), 2), stop(result(lateness: 12_000, assisted: true), 3),
        ])
        XCTAssertEqual(card.rows[0].placeText(in: .english), "0.31 m short")
        XCTAssertEqual(card.rows[1].resultText(in: .english), "1.00 m past · On time · \(card.rows[1].stop.score) points")
        XCTAssertEqual(card.rows[2].timeText(in: .traditionalChinese), "晚 12 秒")
        XCTAssertEqual(card.punctualityText(in: .english), "On time at 2 of 3 stops (66%)")
        XCTAssertEqual(card.accuracyText(in: .traditionalChinese), "平均差 0.44 m")
        XCTAssertEqual(card.notes(in: .english), ["A stop made with the stopping assist earns 75 points at most."])
        let givenUp = try self.card([stop(result())], planned: 4, end: .abandoned)
        XCTAssertEqual(givenUp.notes(in: .traditionalChinese), ["開了 1/4 站，沒有評級。"])
        XCTAssertNil(try self.card([stop(result(outcome: .timedOut))]).accuracyText(in: .english))
    }

    // MARK: The app

    /// The app's target does not build on Linux, so what hooks the screens
    /// up is read as text.
    func testTheAppOpensTheScreensAndItsEndButtonAsksFirst() throws {
        let map3D = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D")
        let controls = try String(contentsOf: map3D.appendingPathComponent("Map3DDriveControls.swift"), encoding: .utf8)
        for text in ["session.leaveManualDrive()", "ManualDriveChallengeFigures(", "ManualDriveChallengeEntry(", "ManualDriveChallengeArrival(",
                     "session.openManualDriveChallenges()", "&& lhs.offersChallenge == rhs.offersChallenge"] {
            XCTAssertTrue(controls.contains(text), text)
        }
        let screen = try String(contentsOf: map3D.appendingPathComponent("Map3DPreviewScreen.swift"), encoding: .utf8)
        XCTAssertTrue(screen.contains(".modifier(ManualDriveChallengeSheets(session: session))"))
        XCTAssertTrue(screen.contains("session.manualDriveChallenge?.sheet != nil"), "no two sheets at once")
    }
}
