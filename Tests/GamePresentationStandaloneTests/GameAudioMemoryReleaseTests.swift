import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1690: memory running short lets go of the cues' players not
/// sounding (``LRUCache/removeAll(where:)`` on the synthesized ones),
/// on the cues' own queue, and of the train pictures past a bound. The app's
/// side is read from its source, which only Xcode builds.
final class GameAudioMemoryReleaseTests: XCTestCase {
    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testRemovingWhereKeepsTheRestInTheirOrder() {
        var cache = LRUCache<String, Int>(capacity: 8)
        for (index, key) in ["a", "b", "c", "d", "e"].enumerated() {
            cache.insert(index, for: key)
        }
        _ = cache.value(for: "a")
        XCTAssertEqual(cache.removeAll(where: { $0.isMultiple(of: 2) && $0 != 0 }), 2)
        XCTAssertEqual(cache.count, 3)
        XCTAssertEqual(cache.keysMostRecentFirst, ["a", "d", "b"])
        XCTAssertNil(cache.peekValue(for: "c"))
        XCTAssertNil(cache.peekValue(for: "e"))
        XCTAssertEqual(cache.removeAll(where: { _ in false }), 0)
        XCTAssertEqual(cache.count, 3)
        // What is left still evicts the least recently used.
        for (index, key) in ["f", "g", "h", "i", "j", "k"].enumerated() {
            cache.insert(10 + index, for: key)
        }
        XCTAssertEqual(cache.count, 8)
        XCTAssertNil(cache.peekValue(for: "b"))
        XCTAssertEqual(cache.removeAll(where: { _ in true }), 8)
        XCTAssertTrue(cache.isEmpty)
        XCTAssertTrue(cache.keysMostRecentFirst.isEmpty)
    }

    func testTheCuesLetGoOnAMemoryWarningOnTheirOwnQueue() throws {
        let audio = try Self.source("RailwayGameApp/App/GameAudio.swift")
        XCTAssertTrue(audio.contains("forName: UIApplication.didReceiveMemoryWarningNotification"))
        XCTAssertTrue(audio.contains("players.releaseMemory()"))
        let release = try XCTUnwrap(audio.range(of: "func releaseMemory() {"))
        let end = try XCTUnwrap(audio.range(of: "func stopPreviews()", range: release.upperBound..<audio.endIndex))
        let body = String(audio[release.upperBound..<end.lowerBound])
        XCTAssertTrue(body.contains("queue.async"), "on the cues' queue, not the main thread")
        XCTAssertTrue(body.contains("isPlaying"), "a player still sounding is kept")
        XCTAssertTrue(body.contains("synthesizedCache.removeAll(where:"))
        XCTAssertTrue(body.contains("synths.removeAll()"))
        XCTAssertFalse(body.contains(".stop()"), "nothing sounding is cut off")
    }

    func testTheTrainPicturesAreBounded() throws {
        let portraits = try Self.source("RailwayGameApp/Views/TrainPortraitView.swift")
        XCTAssertTrue(portraits.contains("static let cacheLimit = 64"))
        XCTAssertTrue(portraits.contains("cache.countLimit = cacheLimit"))
        XCTAssertFalse(portraits.contains("private static let cache = NSCache<NSString, UIImage>()"))
    }
}
