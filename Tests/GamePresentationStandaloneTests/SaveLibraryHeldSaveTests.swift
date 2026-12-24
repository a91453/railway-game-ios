import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1596 (REVIEW-L55 P2-5, P3-3): when an autosave is kept in its
/// row, the comparison with the row's own file and each of its versions
/// reads the autosave's header once, decodes its world at most once, and
/// never holds two whole worlds: equal world bytes are the same game with
/// no decoding, and different bytes compare digests of each world in turn.
final class SaveLibraryHeldSaveTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("SaveLibraryHeldSaveTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testTheSourceIsDecodedAtMostOnceAndSameAndDifferentGamesAreTold() throws {
        let demo = DemoWorld.make(in: .english)
        let data = try SaveLibrary.encode(demo, at: Date(timeIntervalSince1970: 0))
        let source = try write("source.json", data)

        // The same world saved later: the world's bytes are equal, only
        // when it was saved differs (a file encoded again may write its
        // dictionaries' keys in another order).
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains(#""savedAt":"1970-01-01T00:00:00Z""#))
        let later = try write("later.json", Data(text.replacingOccurrences(
            of: #""savedAt":"1970-01-01T00:00:00Z""#, with: #""savedAt":"1970-01-01T00:01:00Z""#).utf8))
        // The same world, its bytes not equal: a space inside its object.
        XCTAssertTrue(text.contains(#""world":{"#))
        let spacedText = text.replacingOccurrences(of: #""world":{"#, with: #""world":{ "#)
        XCTAssertNotEqual(spacedText, text)
        let spaced = try write("spaced.json", Data(spacedText.utf8))
        let spacedAgain = try write("spaced-again.json", Data(spacedText.utf8))
        // A different world under the same summary: a line renamed.
        var renamedWorld = demo
        let line = try XCTUnwrap(renamedWorld.lines.first)
        try renamedWorld.renameLine(line.id, to: line.name + " renamed")
        XCTAssertEqual(SaveSummary(world: renamedWorld), SaveSummary(world: demo))
        let renamed = try write("renamed.json", SaveLibrary.encode(renamedWorld, at: Date(timeIntervalSince1970: 0)))
        // A different summary.
        let blank = try write("blank.json", SaveLibrary.encode(.newGame(), at: Date(timeIntervalSince1970: 0)))

        var held = SaveLibrary.HeldSave(source)

        var kept = SaveLibrary.HeldSave(later)
        XCTAssertTrue(SaveLibrary.holdSameGame(&held, &kept))
        XCTAssertEqual(held.decodes, 0, "equal world bytes are the same game, with no decoding")
        XCTAssertEqual(kept.decodes, 0)

        kept = SaveLibrary.HeldSave(blank)
        XCTAssertFalse(SaveLibrary.holdSameGame(&held, &kept))
        XCTAssertEqual(held.decodes, 0, "a different summary is a different game, with no decoding")

        kept = SaveLibrary.HeldSave(spaced)
        XCTAssertTrue(SaveLibrary.holdSameGame(&held, &kept), "the same world in other bytes")
        XCTAssertEqual(held.decodes, 1)
        XCTAssertEqual(kept.decodes, 1)

        kept = SaveLibrary.HeldSave(renamed)
        XCTAssertFalse(SaveLibrary.holdSameGame(&held, &kept), "a different world under the same summary")
        kept = SaveLibrary.HeldSave(spacedAgain)
        XCTAssertTrue(SaveLibrary.holdSameGame(&held, &kept))
        XCTAssertEqual(held.decodes, 1, "the source's world is decoded once for every file it is compared with")

        // A file that is not a save holds no game.
        let broken = try write("broken.json", Data("not a save".utf8))
        kept = SaveLibrary.HeldSave(broken)
        XCTAssertFalse(SaveLibrary.holdSameGame(&held, &kept))
    }

    /// Equal worlds digest alike, different ones do not.
    func testTheDigestFollowsTheWorld() throws {
        let demo = DemoWorld.make(in: .english)
        XCTAssertEqual(SaveLibrary.digest(of: demo), SaveLibrary.digest(of: DemoWorld.make(in: .english)))
        XCTAssertNotEqual(SaveLibrary.digest(of: demo), SaveLibrary.digest(of: .newGame()))
    }

    private func write(_ name: String, _ data: Data) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }
}
