import Foundation
import XCTest

/// Decision 1676. The app target is outside SwiftPM.
final class CabAndStartViewSourceTests: XCTestCase {
    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp")

    /// Decision 2615: the check that the engine runs, the buffer and
    /// `play()` are one turn of the engine's queue, looked at again right
    /// before playing; nowhere else is the player node touched.
    func testCabChecksLiveGraphBeforeSchedulingAndAgainBeforePlay() throws {
        let source = try String(contentsOf: Self.app.appendingPathComponent("App/CabAnnouncerSpeaker.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private nonisolated static func start("))
        let end = try XCTUnwrap(source.range(of: "private func pauseEngineIfIdle()"))
        let body = source[start.upperBound..<end.lowerBound]
        var from = body.startIndex
        for step in [
            "sessionQueue.async {", "engine.start()", "guard player.engine === engine, engine.isRunning else { return failed() }",
            "player.stop()", "player.scheduleBuffer(", "guard engine.isRunning else { return failed() }", "player.play()",
        ] {
            let found = try XCTUnwrap(body.range(of: step, range: from..<body.endIndex), step)
            from = found.upperBound
        }
        XCTAssertFalse(body.contains("await "))
        XCTAssertFalse(body.contains("@MainActor"))
        XCTAssertEqual(source.components(separatedBy: "player.play()").count, 2)
        XCTAssertEqual(source.components(separatedBy: ".scheduleBuffer(").count, 2)
        for direct in ["playerNode?.stop()", "playerNode?.play()", "playerNode?.pause()", "bus.player.stop()", "bus.player.play()"] {
            XCTAssertFalse(source.contains(direct), direct)
        }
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
