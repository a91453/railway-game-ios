import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1206: high-speed (60× and faster) operational UX guardrail that
/// automatically steps down to 10× without pausing on severe incidents, with
/// anti-spam tracking, per-category mute, one-tap jump, resume speed and
/// trilingual copy.
@MainActor
final class HighSpeedGuardrailTests: XCTestCase {
    func testHighSpeedThresholdStartsAt60x() {
        XCTAssertFalse(HighSpeedGuardrail.isHighSpeed(.paused))
        XCTAssertFalse(HighSpeedGuardrail.isHighSpeed(.x1))
        XCTAssertFalse(HighSpeedGuardrail.isHighSpeed(.x10))
        XCTAssertTrue(HighSpeedGuardrail.isHighSpeed(.x60))
        XCTAssertTrue(HighSpeedGuardrail.isHighSpeed(.normal))
        XCTAssertTrue(HighSpeedGuardrail.isHighSpeed(.double))
        XCTAssertTrue(HighSpeedGuardrail.isHighSpeed(.fast))
    }

    func testWatchPrioritizesStuckTrainOverFullStationAndDeduplicatesUntilCleared() throws {
        var world = try makeWorld(speed: .x60)
        let station = try world.buildStation(named: "Banqiao", at: PlanPoint(x: 4_096, y: 4_096))
        let train = try world.purchaseTrain(named: "Train 1")

        let full = MapAlert(kind: .full(waiting: 320), station: station.id, location: station.location)
        let stuck = MapAlert(kind: .trainStuck(train.id), station: nil, location: station.location)
        let insolvency = MapAlert(kind: .insolvency(days: 5), station: station.id, location: station.location)

        var watch = HighSpeedGuardrail.Watch()
        let first = try XCTUnwrap(watch.evaluate(
            alerts: [insolvency, full, stuck],
            speed: .x60,
            settings: .allOn,
            world: world,
            now: GameTime(seconds: 600),
            language: .english
        ))
        XCTAssertEqual(first.category, .trainStuck)
        XCTAssertEqual(first.subject, "Train 1")
        XCTAssertEqual(first.previousSpeed, .x60)
        XCTAssertEqual(first.slowedTo, .x10)

        // Same stuck train does not re-trigger; next highest unhandled alert (full) can trigger once resumed.
        let second = try XCTUnwrap(watch.evaluate(
            alerts: [insolvency, full, stuck],
            speed: .normal,
            settings: .allOn,
            world: world,
            now: GameTime(seconds: 900),
            language: .english
        ))
        XCTAssertEqual(second.category, .stationFull)
        XCTAssertEqual(second.subject, "Banqiao")
        XCTAssertEqual(second.previousSpeed, .normal)

        // Third unhandled alert: insolvency.
        let third = try XCTUnwrap(watch.evaluate(
            alerts: [insolvency, full, stuck],
            speed: .fast,
            settings: .allOn,
            world: world,
            now: GameTime(seconds: 1_200),
            language: .english
        ))
        XCTAssertEqual(third.category, .cashCrisis)

        // Once all three are acknowledged, nothing triggers while they persist.
        XCTAssertNil(watch.evaluate(
            alerts: [insolvency, full, stuck],
            speed: .x60,
            settings: .allOn,
            world: world,
            now: GameTime(seconds: 1_500),
            language: .english
        ))

        // After the full station clears and later recurs, it triggers again.
        XCTAssertNil(watch.evaluate(
            alerts: [insolvency, stuck],
            speed: .x60,
            settings: .allOn,
            world: world,
            now: GameTime(seconds: 1_800),
            language: .english
        ))
        let recurred = try XCTUnwrap(watch.evaluate(
            alerts: [insolvency, full, stuck],
            speed: .x60,
            settings: .allOn,
            world: world,
            now: GameTime(seconds: 2_100),
            language: .english
        ))
        XCTAssertEqual(recurred.category, .stationFull)
    }

    func testDisabledOrMutedCategoriesDoNotTrigger() throws {
        var world = try makeWorld(speed: .x60)
        let station = try world.buildStation(named: "Taipei", at: PlanPoint(x: 4_096, y: 4_096))
        let full = MapAlert(kind: .full(waiting: 400), station: station.id, location: station.location)
        let crowded = MapAlert(kind: .crowded(waiting: 150), station: station.id, location: station.location)

        var watch = HighSpeedGuardrail.Watch()
        // Crowded (not full) never slows down high speed.
        XCTAssertNil(watch.evaluate(alerts: [crowded], speed: .x60, settings: .allOn, world: world, now: .zero, language: .english))
        // Disabled master switch never slows down.
        XCTAssertNil(watch.evaluate(alerts: [full], speed: .x60, settings: .off, world: world, now: .zero, language: .english))
        // Muted stationFull category never slows down.
        var muted = HighSpeedGuardrail.Settings.allOn
        muted.set(.stationFull, enabled: false)
        XCTAssertNil(watch.evaluate(alerts: [full], speed: .x60, settings: muted, world: world, now: .zero, language: .english))
        // Speed below 60× (10×) never slows down.
        XCTAssertNil(watch.evaluate(alerts: [full], speed: .x10, settings: .allOn, world: world, now: .zero, language: .english))
    }

    func testSessionSlowsDownFrom60xTo10xWithoutPausingAndSupportsJumpAndResume() throws {
        var world = try makeWorld(width: 16_384, height: 8_192, speed: .x60)
        let a = try world.buildStation(named: "Alpha", at: PlanPoint(x: 4_096, y: 4_096))
        let b = try world.buildStation(named: "Beta", at: PlanPoint(x: 12_288, y: 4_096))
        try world.createLine(named: "Main", stops: [a.id, b.id])
        // Fill station Alpha to capacity so mapAlerts() emits .full.
        try world.setStationDemand(a.id, to: StationDemand(kind: .residential, dailyTrips: 100_000))
        try world.setStationDemand(b.id, to: StationDemand(kind: .office, dailyTrips: 1_000))
        // Advance until Alpha is full at normal speed before turning the guardrail on.
        world.setSpeed(.normal)
        for _ in 0..<600 {
            try world.advance(ticks: 1)
            if world.mapAlerts().contains(where: { if case .full = $0.kind { return true }; return false }) { break }
        }
        XCTAssertTrue(world.mapAlerts().contains(where: { if case .full = $0.kind { return true }; return false }),
                      "precondition: at least one station is full")
        world.setSpeed(.x60)

        let session = GameSession(world: world, language: .english)
        session.pausesForImportantEvents = false
        session.highSpeedGuardrailSettings = .allOn

        // One tick at 60× steps down smoothly to 10× without pausing.
        session.advance(realElapsed: GameSession.tickInterval)
        XCTAssertEqual(session.world.clock.speed, .x10)
        XCTAssertFalse(session.world.clock.isPaused)
        let notice = try XCTUnwrap(session.highSpeedGuardrailNotice)
        XCTAssertEqual(notice.category, .stationFull)
        XCTAssertEqual(notice.previousSpeed, .x60)
        XCTAssertEqual(notice.slowedTo, .x10)

        // Resume brings speed back to 60× and clears the banner.
        session.resumeSpeedAfterGuardrail()
        XCTAssertEqual(session.world.clock.speed, .x60)
        XCTAssertNil(session.highSpeedGuardrailNotice)

        // Advancing again while the same station remains full does not spam slowdown.
        session.advance(realElapsed: GameSession.tickInterval)
        XCTAssertEqual(session.world.clock.speed, .x60)
        XCTAssertNil(session.highSpeedGuardrailNotice)

        // Reset watcher and verify one-tap jump selects the affected station.
        session.highSpeedGuardrailWatch.reset()
        session.advance(realElapsed: GameSession.tickInterval)
        let jumpNotice = try XCTUnwrap(session.highSpeedGuardrailNotice)
        let openLines = session.goToHighSpeedGuardrailNotice()
        XCTAssertFalse(openLines)
        XCTAssertNil(session.highSpeedGuardrailNotice)
        XCTAssertEqual(session.selectedStationID, jumpNotice.alert.station)
    }

    func testGuardrailCopyAndHelpEntryAreTranslatedToJapanese() throws {
        let stationAlert = MapAlert(kind: .full(waiting: 250), station: nil, location: PlanPoint(x: 0, y: 0))
        let notice = HighSpeedGuardrail.Notice(
            alert: stationAlert,
            category: .stationFull,
            subject: "板橋",
            previousSpeed: .x60,
            triggeredAt: .zero
        )
        XCTAssertNotEqual(notice.headline(in: .japanese), notice.headline(in: .english))
        XCTAssertNotEqual(notice.detail(in: .japanese), notice.detail(in: .english))
        XCTAssertNotEqual(notice.jumpTitle(in: .japanese), notice.jumpTitle(in: .english))
        XCTAssertNotEqual(notice.resumeTitle(in: .japanese), notice.resumeTitle(in: .english))
        XCTAssertNotEqual(HighSpeedGuardrail.settingTitle(in: .japanese), HighSpeedGuardrail.settingTitle(in: .english))
        XCTAssertNotEqual(HighSpeedGuardrail.settingFooter(in: .japanese), HighSpeedGuardrail.settingFooter(in: .english))

        let entry = try XCTUnwrap(HelpGuide.entries.first { $0.id == "highSpeedGuardrail" })
        XCTAssertTrue(HelpGuide.entries(matching: "高倍速").contains(entry))
        XCTAssertTrue(HelpGuide.entries(matching: "high speed").contains(entry))
        XCTAssertNotEqual(entry.question(in: .japanese), entry.question(in: .english))
        XCTAssertNotEqual(entry.answer(in: .japanese), entry.answer(in: .english))
    }
}
