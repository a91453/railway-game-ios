import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1072: presentation tests for career goal options, progress,
/// celebration summary, Japanese translations, and one-time dismissal.
@MainActor
final class CareerGoalPresentationTests: XCTestCase {
    func testNewGameOptionsCareerGoalDefaultsToNoneAndDecodesOldJSON() throws {
        let oldJSON = #"{"difficulty":"standard","buildingMaterials":true,"outsideConnections":true,"realTransfers":true,"buysMap":true}"#
        let decoded = try JSONDecoder().decode(NewGameOptions.self, from: Data(oldJSON.utf8))
        XCTAssertEqual(decoded.careerGoal, .none)
        XCTAssertNil(decoded.careerGoal.careerGoal)
    }

    func testNewGameOptionsApplySetsCareerGoalAndSkipsRealLinesOnBlankMap() throws {
        var options = NewGameOptions()
        options.careerGoal = .population
        var blank = GameWorld.newGame(eventSeed: 1)
        options.apply(to: &blank)
        XCTAssertEqual(blank.careerGoal?.goal, .population(CareerGoal.defaultPopulationTarget))

        // acquireAllRealLines does not attach to a blank map without geoAnchor.
        options.careerGoal = .acquireAllRealLines
        var blankForRealLines = GameWorld.newGame(eventSeed: 2)
        options.apply(to: &blankForRealLines)
        XCTAssertNil(blankForRealLines.careerGoal)

        // On a real-world map (with geoAnchor), acquireAllRealLines applies.
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 250_478_000, longitude: 1_215_170_000))
        var realWorld = GameWorld.newGame(anchor: anchor, eventSeed: 3)
        options.apply(to: &realWorld)
        XCTAssertEqual(realWorld.careerGoal?.goal, .acquireAllRealLines)
    }

    func testSessionCelebrationPendingTriggersOnceAndStaysDismissed() throws {
        var world = GameWorld.newGame(eventSeed: 42)
        try world.setCareerGoal(.population(100))
        let cell = LandCell(row: 0, column: 0, use: .residential, residents: 200, jobs: 0)
        try world.setLand([cell])

        let session = GameSession(world: world, language: .traditionalChinese)
        var playedCues: [SoundCue] = []
        session.playSound = { playedCues.append($0) }

        XCTAssertFalse(session.careerGoalCelebrationPending)
        XCTAssertNil(session.careerGoalCelebration)
        XCTAssertNotNil(session.careerGoalProgress)

        // Advance one full day through GameSession so midnight judgement runs.
        session.advance(ticks: Int(GameTime.minutesPerDay) + 1)

        XCTAssertTrue(session.careerGoalCelebrationPending)
        XCTAssertTrue(playedCues.contains(.goalMet))
        let celebration = try XCTUnwrap(session.careerGoalCelebration)
        XCTAssertEqual(celebration.headline, "達成經營志向")
        XCTAssertEqual(celebration.achievedDayText, "於第 1 天達成")
        XCTAssertFalse(celebration.stats.isEmpty)

        // Dismissing marks creditsShown in GameWorld so it never pops up again.
        session.dismissCareerGoalCelebration()
        XCTAssertFalse(session.careerGoalCelebrationPending)
        XCTAssertEqual(session.world.careerGoal?.creditsShown, true)

        // Another day passing does not re-trigger celebration or sound.
        playedCues.removeAll()
        session.advance(ticks: Int(GameTime.minutesPerDay) + 1)
        XCTAssertFalse(session.careerGoalCelebrationPending)
        XCTAssertFalse(playedCues.contains(.goalMet))
    }

    func testCareerGoalTextAvailableInEnglishTraditionalChineseAndJapanese() throws {
        for choice in NewGameOptions.CareerGoalChoice.allCases {
            for language in DisplayLanguage.allCases {
                XCTAssertFalse(choice.title(in: language).isEmpty)
                XCTAssertFalse(choice.detail(in: language).isEmpty)
            }
            // Verify Japanese table actually translated the title (differs from English).
            XCTAssertNotEqual(choice.title(in: .japanese), choice.title(in: .english))
        }
    }
}
