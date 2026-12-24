import Foundation
import XCTest

/// Decision 1676. The app target is outside SwiftPM.
final class CabAndStartViewSourceTests: XCTestCase {
    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp")

    func testCabChecksLiveGraphBeforeSchedulingAndAgainBeforePlay() throws {
        let source = try String(contentsOf: Self.app.appendingPathComponent("App/CabAnnouncerSpeaker.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "let started = await Self.startOffMain"))
        let gate = try XCTUnwrap(source[start.upperBound...].range(of: "func canPlay() -> Bool {"))
        let body = source[gate.upperBound...].prefix { $0 != "}" }
        for condition in [
            "!Task.isCancelled", "playbackGeneration == generation", "audioEngine === bus.engine",
            "playerNode === bus.player", "bus.player.engine === bus.engine", "bus.engine.isRunning"
        ] {
            XCTAssertTrue(body.contains(condition), condition)
        }
        let continuation = try XCTUnwrap(source[gate.upperBound...].range(of: "await withCheckedContinuation"))
        let schedule = try XCTUnwrap(source[continuation.upperBound...].range(of: "bus.player.scheduleBuffer("))
        let play = try XCTUnwrap(source[schedule.upperBound...].range(of: "bus.player.play()"))
        for block in [source[continuation.upperBound..<schedule.lowerBound], source[schedule.upperBound..<play.lowerBound]] {
            let check = try XCTUnwrap(block.range(of: "guard canPlay() else {"))
            let afterCheck = block[check.upperBound...]
            XCTAssertTrue(afterCheck.contains("continuation.resume(returning: false)"))
            XCTAssertTrue(afterCheck.contains("return\n"))
            XCTAssertFalse(afterCheck.contains("await "))
        }
        XCTAssertEqual(source.components(separatedBy: "bus.player.play()").count, 2)
    }

    func testHighSpeedTitleInBothStartPathsAndCatalog() throws {
        let view = try String(contentsOf: Self.app.appendingPathComponent("Views/StartView.swift"), encoding: .utf8)
        let key = "Taiwan High Speed Rail"
        XCTAssertEqual(view.components(separatedBy: "title: String(localized: \"\(key)\")").count - 1, 2)
        let data = try Data(contentsOf: Self.app.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        let translations = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: Any]])
        for (locale, title) in ["zh-Hant": "台灣高鐵", "ja": "台湾高速鉄道"] {
            let unit = try XCTUnwrap(translations[locale]?["stringUnit"] as? [String: String])
            XCTAssertEqual(unit["value"], title)
        }
    }
}
