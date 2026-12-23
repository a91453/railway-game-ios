import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1890: a lesson started from the player's own game goes back to
/// it (``GameLauncher/gameBeforeLesson``,
/// ``GameLauncher/returnToGameBeforeLesson()``).
@MainActor
final class GameLauncherLessonReturnTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/")

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("LessonReturn-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeLauncher() -> GameLauncher {
        GameLauncher(library: SaveLibrary(directory: directory), language: .english)
    }

    /// A launcher playing a new game a few minutes in, and its world.
    private func playing() throws -> (GameLauncher, GameWorld) {
        let launcher = makeLauncher()
        launcher.startNewGame()
        let session = try XCTUnwrap(launcher.session)
        session.advance(ticks: 7)
        return (launcher, session.world)
    }

    private func goBack(_ launcher: GameLauncher) async {
        XCTAssertTrue(launcher.returnToGameBeforeLesson())
        await launcher.gameKept()
        await launcher.returningFromLesson?.value
    }

    func testTheTutorialGoesBackToTheGameItWasStartedFrom() async throws {
        let (launcher, world) = try playing()
        XCTAssertNil(launcher.gameBeforeLesson, "no lesson yet")
        launcher.chooseFirstLineGuide(.tutorial)
        await launcher.gameKept()
        XCTAssertEqual(launcher.session?.lesson?.number, 1)
        let entry = try XCTUnwrap(launcher.gameBeforeLesson)
        XCTAssertEqual(entry.kind, .manual, "kept as a save of the player's own")

        await goBack(launcher)
        let back = try XCTUnwrap(launcher.session)
        XCTAssertNil(back.lesson)
        XCTAssertEqual(back.world.clock.now, world.clock.now, "where it was left")
        XCTAssertEqual(launcher.gameRow, entry.row, "in its own row")
        XCTAssertNil(launcher.gameBeforeLesson, "back: nothing to go back to")
        XCTAssertFalse(launcher.returnToGameBeforeLesson())
    }

    /// The next lesson, or the same again, keeps the way back to the game
    /// the first was started from, not to the lesson before.
    func testLessonsOneAfterAnotherKeepTheWayBack() async throws {
        let (launcher, _) = try playing()
        launcher.startLesson(Lesson.all[0])
        await launcher.gameKept()
        let first = try XCTUnwrap(launcher.gameBeforeLesson)
        for lesson in [Lesson.all[0], Lesson.all[1]] {
            launcher.startLesson(lesson)
            await launcher.gameKept()
            XCTAssertEqual(launcher.session?.lesson?.id, lesson.id)
            XCTAssertEqual(launcher.gameBeforeLesson?.id, first.id)
        }
        await goBack(launcher)
        XCTAssertNil(launcher.session?.lesson)
        XCTAssertEqual(launcher.gameRow, first.row)
    }

    /// A game loaded from a save, played on and left for a lesson, comes
    /// back in the row it has, as it was left.
    func testAGameWithARowComesBackAsItWasLeft() async throws {
        let (launcher, _) = try playing()
        await launcher.saveCurrentGame().value
        let session = try XCTUnwrap(launcher.session)
        let row = try XCTUnwrap(launcher.gameRow)
        session.advance(ticks: 30)
        let left = session.world.clock.now
        launcher.startLesson(Lesson.all[0])
        await launcher.gameKept()
        XCTAssertEqual(launcher.gameBeforeLesson?.row, row)
        await goBack(launcher)
        XCTAssertEqual(launcher.gameRow, row)
        XCTAssertEqual(launcher.session?.world.clock.now, left, "with what was played since it was saved")
    }

    /// Left just as it was saved, the row itself holds it.
    func testAGameLeftAsItWasSavedComesBackFromItsRow() async throws {
        let (launcher, world) = try playing()
        await launcher.saveCurrentGame().value
        let row = try XCTUnwrap(launcher.gameRow)
        launcher.startLesson(Lesson.all[0])
        await launcher.gameKept()
        XCTAssertEqual(launcher.gameBeforeLesson?.id, row)
        await goBack(launcher)
        XCTAssertEqual(launcher.gameRow, row)
        XCTAssertEqual(launcher.session?.world.clock.now, world.clock.now)
    }

    func testALessonFromTheStartScreenHasNoWayBack() async throws {
        let launcher = makeLauncher()
        launcher.startLesson(Lesson.all[0])
        XCTAssertNotNil(launcher.session?.lesson)
        XCTAssertNil(launcher.gameBeforeLesson)
        launcher.startLesson(Lesson.all[0])
        await launcher.gameKept()
        XCTAssertNil(launcher.gameBeforeLesson, "nor the lesson after it: a lesson is not the player's game")

        // One left for the start screen, too: a game in the saves is not
        // the game this lesson was started from.
        let (other, _) = try playing()
        other.returnToStart()
        other.startLesson(Lesson.all[0])
        XCTAssertNotNil(other.session?.lesson)
        XCTAssertNil(other.gameBeforeLesson)
    }

    func testTheAppOpenedAgainOffersNothing() async throws {
        let (launcher, _) = try playing()
        launcher.startLesson(Lesson.all[0])
        await launcher.gameKept()
        XCTAssertNotNil(launcher.gameBeforeLesson)
        launcher.returnToStart()
        let again = makeLauncher()
        await again.continueGame()?.value
        XCTAssertNotNil(again.session?.lesson, "the lesson goes on")
        XCTAssertNil(again.gameBeforeLesson)
    }

    func testADeletedGameIsNotOffered() async throws {
        let (launcher, _) = try playing()
        launcher.startLesson(Lesson.all[0])
        await launcher.gameKept()
        let entry = try XCTUnwrap(launcher.gameBeforeLesson)
        await launcher.delete(entry).value
        XCTAssertNil(launcher.gameBeforeLesson)
        XCTAssertFalse(launcher.returnToGameBeforeLesson())
    }

    /// The save damaged since the list was read: the player stays in the
    /// lesson and is told.
    func testAGameThatCannotBeReadLeavesThePlayerInTheLesson() async throws {
        let (launcher, _) = try playing()
        launcher.startLesson(Lesson.all[0])
        await launcher.gameKept()
        let lesson = try XCTUnwrap(launcher.session), entry = try XCTUnwrap(launcher.gameBeforeLesson)
        try Data("damaged".utf8).write(to: directory.appendingPathComponent(entry.id))
        await goBack(launcher)
        XCTAssertTrue(launcher.session === lesson)
        XCTAssertEqual(lesson.message?.kind, .failure)
        XCTAssertNil(launcher.message, "said once, in the lesson")
    }

    func testItsWords() {
        XCTAssertEqual(LessonResult.backText(in: .traditionalChinese), "回到剛才那局")
        for words in [LessonResult.backText, LessonResult.backNote] {
            XCTAssertEqual(Set([DisplayLanguage.english, .traditionalChinese, .japanese].map(words)).count, 3)
        }
    }
}
