import Foundation
import GameCore
import GamePresentation
import XCTest

/// Decision 1677 (L58 P1-5): the game being played is written before a
/// lesson or a friend's network opens in its place, a save is renamed or
/// deleted, and an earlier autosave is gone back to, all on the saves'
/// queue, off the main thread, one after another in the order asked; the
/// main thread never waits for a whole game to be encoded and written
/// (`GameLauncher`'s `queueAfterSaves`).
final class GameLauncherQueuedSaveTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("GameLauncherQueuedSaveTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_790_942_400 + seconds)
    }

    /// `data`'s JSON with every object's keys sorted.
    private func canonical(_ data: Data) throws -> Data {
        try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: data), options: [.sortedKeys])
    }

    /// A lesson started in a game opens once the game is written, off the
    /// main thread: until then the game stays, stopped, and a second switch
    /// asked meanwhile is not taken; then the game is in the saves.
    @MainActor
    func testTheGameIsWrittenOffTheMainThreadBeforeALessonOpens() async throws {
        let library = SaveLibrary(directory: directory)
        let launcher = GameLauncher(library: library, language: .english)
        launcher.openDemo()
        let game = try XCTUnwrap(launcher.session)
        let world = game.worldToSave

        XCTAssertTrue(launcher.startLesson(Lesson.all[1]), "under way")
        XCTAssertTrue(launcher.isKeepingGame)
        XCTAssertTrue(launcher.session === game, "the game stays until it is written")
        XCTAssertFalse(launcher.startLesson(Lesson.all[2]), "one switch at a time")
        await launcher.gameKept()

        XCTAssertFalse(launcher.isKeepingGame)
        XCTAssertEqual(launcher.session?.lesson?.number, 2)
        XCTAssertEqual(launcher.preferences.lessonPlays?[Lesson.all[1].id]?.starts, 1)
        XCTAssertNil(launcher.preferences.lessonPlays?[Lesson.all[2].id], "the switch asked meanwhile was not taken")
        XCTAssertTrue(library.entries().contains { (try? library.load($0)) == world }, "the game left is in the saves")
    }

    /// With no game open, a lesson opens at once, as before.
    @MainActor
    func testWithNoGameALessonOpensAtOnce() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        XCTAssertTrue(launcher.startLesson(Lesson.all[0]))
        XCTAssertFalse(launcher.isKeepingGame)
        XCTAssertEqual(launcher.session?.lesson?.number, 1)
    }

    /// Saves queued one after another are written in the order asked: the
    /// autosave is the last one asked for.
    @MainActor
    func testSavesQueuedInARowAreWrittenInOrderTheLastOneKept() async throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        launcher.openDemo()
        let world = try XCTUnwrap(launcher.session).worldToSave
        let writes = [0.0, 60, 120].compactMap { launcher.autosaveInBackground(at: date($0)) }
        XCTAssertEqual(writes.count, 3)
        await launcher.savesWritten()
        let autosave = directory.appendingPathComponent("autosave.json")
        XCTAssertEqual(try canonical(Data(contentsOf: autosave)), try canonical(SaveLibrary.encode(world, at: date(120))))
    }

    /// A delete asked while a save is still being written waits for it on
    /// the saves' queue; the list read with it has both.
    @MainActor
    func testADeleteWaitsForTheSaveQueuedBeforeItAndTheListHasBoth() async throws {
        let library = SaveLibrary(directory: directory)
        let mine = try library.save(DemoWorld.make(in: .english), as: .manual, at: date(0))
        let launcher = GameLauncher(library: library, language: .english)
        XCTAssertEqual(launcher.entries.map(\.id), [mine.id])
        launcher.openDemo()
        launcher.autosaveInBackground(at: date(60))
        await launcher.delete(mine).value
        XCTAssertNil(launcher.message)
        XCTAssertFalse(launcher.entries.contains { $0.id == mine.id }, "deleted")
        XCTAssertTrue(launcher.entries.contains { $0.kind == .autosave }, "the autosave queued before it was written first")
    }

    /// A rename that fails says so on the start screen, and the list is
    /// read again all the same.
    @MainActor
    func testARenameThatFailsSaysSo() async throws {
        let library = SaveLibrary(directory: directory)
        let mine = try library.save(DemoWorld.make(in: .english), as: .manual, at: date(0))
        let launcher = GameLauncher(library: library, language: .english)
        try FileManager.default.removeItem(at: directory)
        await launcher.rename(mine, to: "Gone").value
        XCTAssertEqual(launcher.message?.kind, .failure)
        XCTAssertFalse(launcher.entries.contains { $0.id == mine.id }, "the list read again")
    }

    // MARK: - The source

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The body of `func name(` within `text`, to the first closing brace
    /// at its own indentation.
    private func function(_ name: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "func \(name)("), name)
        let line = text[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(line.prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), name)
        return String(text[start.lowerBound..<end.upperBound])
    }

    /// Only the two waits decision 1677 leaves are on the main thread (the
    /// list read, and a file moved or a list read after the saves); no
    /// game is written while the main thread waits but the one the tests'
    /// ``GameLauncher/autosaveCurrentGame(at:refreshing:)`` writes and the
    /// UI tests' launch (`readsSavesAtOnce`).
    func testNoGameIsWrittenWhileTheMainThreadWaits() throws {
        let launcher = try source("Sources/GamePresentation/GameLauncher.swift")
        XCTAssertEqual(launcher.components(separatedBy: "saveQueue.sync").count - 1, 2, "refresh() and afterSaves alone")
        let code = launcher.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        let waitingWrites = code.filter { $0.contains("afterSaves {") && ($0.contains("library.save(") || $0.contains("saveAutosaveSlot(")) }
        XCTAssertEqual(waitingWrites.count, 1, "autosaveCurrentGame's alone: \(waitingWrites)")
        XCTAssertTrue(try function("autosaveCurrentGame", in: launcher).contains("library.save("))

        for name in ["keepPlayersGame", "rename", "delete"] {
            let body = try function(name, in: launcher)
            XCTAssertFalse(body.contains("autosaveCurrentGame("), name)
            XCTAssertFalse(body.contains("try afterSaves"), name)
        }
        let keeping = try function("keepingGameFirst", in: launcher)
        XCTAssertTrue(keeping.contains("queueAfterSaves("), "the game kept is written on the saves' queue")
        XCTAssertTrue(try function("changeSaves", in: launcher).contains("queueAfterSaves("))
    }

    /// The app never calls the launcher's waiting writes: Back to Start is
    /// `returnToStartInBackground()`, and leaving the foreground autosaves
    /// in the background in the time iOS gives it.
    func testTheAppNeverWaitsForAGameToBeWritten() throws {
        let app = Self.root.appendingPathComponent("RailwayGameApp")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && !$0.path.contains("/UITests/") }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(text.contains(".autosaveCurrentGame("), file.lastPathComponent)
            XCTAssertFalse(text.contains(".returnToStart()"), file.lastPathComponent)
        }
        let appRoot = try source("RailwayGameApp/App/RailwayGameApp.swift")
        XCTAssertTrue(appRoot.contains("beginBackgroundTask(withName:"), "the app asks iOS for the time to finish the autosave")
        XCTAssertTrue(appRoot.contains("await launcher.savesWritten()"))
        XCTAssertTrue(appRoot.contains("endBackgroundTask("))
    }
}
