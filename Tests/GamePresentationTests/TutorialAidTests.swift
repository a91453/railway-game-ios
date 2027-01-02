@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2558 (P1-2): a lesson never leaves the player with nothing to
/// do. The last step offers no "Skip this step", which did nothing there, and
/// a company that has spent everything and has no train to earn with is given
/// what the step takes. No other game's money is touched.
@MainActor
final class TutorialAidTests: XCTestCase {
    // MARK: Skip this step

    func testTheLastStepOffersNoSkip() throws {
        for lesson in Lesson.all {
            let session = GameSession(world: .newGame(lesson: lesson), language: .english)
            session.startTutorial()
            let first = try XCTUnwrap(session.tutorial)
            XCTAssertFalse(first.isLastStep, "lesson \(lesson.number)")
            session.startTutorial(atStep: try XCTUnwrap(lesson.guide.last).id)
            let last = try XCTUnwrap(session.tutorial)
            XCTAssertTrue(last.isLastStep, "lesson \(lesson.number)")
            let problem = TutorialHint("No.", isProblem: true)
            for hint in [nil, problem] {
                XCTAssertFalse(last.offersSkip(hint: hint, isDone: false, waited: true), "lesson \(lesson.number)")
            }
            session.skipTutorialStep()
            XCTAssertEqual(session.tutorial?.index, last.index, "it would do nothing")
        }
    }

    func testTheOtherStepsOfferSkipAsBefore() throws {
        let session = GameSession(world: .newGame(lesson: Lesson.all[0]), language: .english)
        session.startTutorial()
        let tutorial = try XCTUnwrap(session.tutorial)
        XCTAssertFalse(tutorial.offersSkip(hint: nil, isDone: false, waited: false), "not at once")
        XCTAssertTrue(tutorial.offersSkip(hint: nil, isDone: false, waited: true))
        XCTAssertTrue(tutorial.offersSkip(hint: TutorialHint("No.", isProblem: true), isDone: false, waited: false))
        XCTAssertFalse(tutorial.offersSkip(hint: TutorialHint("Tap there."), isDone: false, waited: false))
        XCTAssertFalse(tutorial.offersSkip(hint: nil, isDone: true, waited: true))
    }

    // MARK: The aid

    /// Lesson 1, everything spent before the first track: the company gets
    /// 1.5 times the least the step takes, once, and is told.
    func testALessonOutOfCashIsGivenWhatTheStepTakes() throws {
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let session = try session(lesson: 1, balance: 0, atStep: "track.draw", language: language)
            let least = try XCTUnwrap(session.tutorialStepMinimumCost)
            XCTAssertGreaterThan(least, .zero)
            XCTAssertEqual(session.world.economy.balance, Money(least.amount * 3 / 2))
            XCTAssertEqual(session.message?.kind, .success)
            XCTAssertTrue(try XCTUnwrap(session.message?.text).contains(session.world.economy.balance.moneyText), "\(language)")
            XCTAssertNil(session.tutorialAidTarget, "no longer stuck")

            let given = session.world.economy.balance
            session.giveTutorialAidIfStuck()
            XCTAssertEqual(session.world.economy.balance, given, "once")
        }
        let words = try ["track.draw"].map { try session(lesson: 1, balance: 0, atStep: $0, language: .japanese).message?.text }
        XCTAssertTrue(try XCTUnwrap(words[0]).contains("補助金"))
    }

    /// Every step that costs something can be left without cash.
    func testEveryBuildingStepOfTheFirstLessonIsCovered() throws {
        for id in ["track.draw", "track.build", "station.first.site", "station.first.build", "line.create"] {
            let session = try session(lesson: 1, balance: 0, atStep: id)
            let least = try XCTUnwrap(session.tutorialStepMinimumCost, id)
            XCTAssertTrue(session.world.economy.canAfford(least), id)
        }
        // Opening a tool costs nothing.
        let free = try session(lesson: 1, balance: 0, atStep: "build.network")
        XCTAssertNil(free.tutorialStepMinimumCost)
        XCTAssertEqual(free.world.economy.balance, .zero)
    }

    /// Spent while the step is on screen: the refusal that says so brings it.
    func testARefusalForWantOfCashBringsTheAid() throws {
        let session = try session(lesson: 1, balance: nil, atStep: "track.draw")
        XCTAssertNil(session.tutorialAidTarget, "a new lesson has the money for its line")
        let before = session.world.economy.balance
        session.logging(.tutorialAid(upTo: .zero)) { $0.economy = GameEconomy(balance: Money(1), costs: $0.economy.costs) }
        XCTAssertLessThan(session.world.economy.balance, before)
        session.message = StatusMessage(kind: .failure, text: "Not enough cash.")
        XCTAssertGreaterThan(session.world.economy.balance, Money(1))
        XCTAssertEqual(session.message?.kind, .success)
        XCTAssertFalse(try XCTUnwrap(session.message?.text).contains("Not enough cash."), "out of date")
    }

    func testEnoughCashGetsNothing() throws {
        let least = try XCTUnwrap(try session(lesson: 1, balance: nil, atStep: "track.draw").tutorialStepMinimumCost)
        XCTAssertEqual(try session(lesson: 1, balance: least, atStep: "track.draw").world.economy.balance, least)
        let short = try session(lesson: 1, balance: least - Money(1), atStep: "track.draw")
        XCTAssertEqual(short.world.economy.balance, Money(least.amount * 3 / 2))
    }

    /// Lesson 4 opens with the first line running: its fares pay, as the card
    /// says (decision 376).
    func testACompanyWhoseTrainsEarnWaitsForTheFares() throws {
        let session = try session(lesson: 4, balance: 0, atStep: "lesson.4.track")
        XCTAssertNotNil(session.tutorialStepMinimumCost)
        XCTAssertNil(session.tutorialAidTarget)
        XCTAssertEqual(session.world.economy.balance, .zero)
    }

    /// The same step over a player's own game, opened from the menu, and a
    /// game with no tutorial: their money is what the player made of it.
    func testNoOtherGameIsGivenAnything() throws {
        var world = GameWorld.newGame()
        world.economy = GameEconomy(balance: .zero, costs: world.economy.costs)
        XCTAssertNil(world.lesson)
        let session = GameSession(world: world, language: .english)
        session.startTutorial(atStep: "track.draw")
        XCTAssertEqual(session.tutorial?.step.id, "track.draw")
        XCTAssertNotNil(session.tutorialStepMinimumCost)
        session.message = StatusMessage(kind: .failure, text: "Not enough cash.")
        XCTAssertEqual(session.world.economy.balance, .zero)
        XCTAssertEqual(session.message?.text, "Not enough cash.")

        let plain = GameSession(world: world, language: .english)
        plain.message = StatusMessage(kind: .failure, text: "Not enough cash.")
        plain.giveTutorialAidIfStuck()
        XCTAssertEqual(plain.world.economy.balance, .zero)

        // A lesson whose tutorial is put away is played like any other.
        let lesson = try self.session(lesson: 1, balance: 0, atStep: nil)
        lesson.giveTutorialAidIfStuck()
        XCTAssertEqual(lesson.world.economy.balance, .zero)
    }

    func testUnlimitedFundsAreLeftAlone() throws {
        var world = GameWorld.newGame(lesson: Lesson.all[0])
        world.economy = GameEconomy(balance: .zero, costs: world.economy.costs)
        world.setUnlimitedFunds(true)
        XCTAssertEqual(world.grantTutorialAid(upTo: 1_000), .zero)
        XCTAssertEqual(world.economy.balance, .zero)
    }

    // MARK: The records

    /// Not income: no ledger row, no fares, and the save keeps its version.
    func testTheAidIsNoIncomeAndSavesAsBefore() throws {
        var world = GameWorld.newGame(lesson: Lesson.all[0])
        world.economy = GameEconomy(balance: .zero, costs: world.economy.costs)
        let accounts = world.accounts
        XCTAssertEqual(world.grantTutorialAid(upTo: 5_000), 5_000)
        XCTAssertEqual(world.grantTutorialAid(upTo: 5_000), .zero)
        XCTAssertEqual(world.grantTutorialAid(upTo: 4_000), .zero, "it takes nothing back")
        XCTAssertEqual(world.accounts, accounts)
        XCTAssertEqual(SavedGame.currentVersion, 131)
        let data = try JSONEncoder().encode(world)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: data), world)
    }

    /// A problem report plays the aid again, where no tutorial is open.
    func testTheCommandLogPlaysItAgain() throws {
        var world = GameWorld.newGame(lesson: Lesson.all[0])
        world.economy = GameEconomy(balance: .zero, costs: world.economy.costs)
        let session = GameSession(world: world, language: .english)
        session.startTutorial(atStep: "track.draw")
        let entries = session.commandLog.entries
        XCTAssertEqual(entries.count, 1)
        let again = try JSONDecoder().decode([CommandLog.Entry].self, from: JSONEncoder().encode(entries))
        XCTAssertEqual(again, entries)
        let game = HeadlessGame(world: world)
        _ = game.replay(again)
        XCTAssertEqual(game.world.economy.balance, session.world.economy.balance)
    }

    // MARK: -

    /// Lesson `number` at step `atStep` (`nil`: its tutorial not open), with
    /// `balance` in hand (`nil`: what the lesson starts with).
    private func session(lesson number: Int, balance: Money?, atStep id: String?, language: DisplayLanguage = .english) throws -> GameSession {
        var world = GameWorld.newGame(lesson: Lesson.all[number - 1])
        if let balance { world.economy = GameEconomy(balance: balance, costs: world.economy.costs) }
        let session = GameSession(world: world, language: language)
        if let id {
            session.startTutorial(atStep: id)
            XCTAssertEqual(session.tutorial?.step.id, id)
        }
        return session
    }
}
