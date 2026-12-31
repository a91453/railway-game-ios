import Foundation
@testable import GameCore
import GamePresentation
import XCTest

final class SaveAutosaveSelfCheckAndPrivacyTests: XCTestCase {
    func testInvalidSnapshotsPreserveFiveSlotsAndNewsUntilHealthyRotation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = SaveLibrary(directory: directory)
        let world = GameWorld.newGame()
        for minute in 1...5 {
            try library.saveAutosaveSlot(world, news: NewsLog(), at: Date(timeIntervalSince1970: Double(minute) * 60))
        }
        func snapshot() throws -> [String: Data] {
            var files: [String: Data] = [:]
            for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                files[url.lastPathComponent] = try Data(contentsOf: url)
            }
            return files
        }
        let before = try snapshot()
        XCTAssertEqual(before.count, 10)
        var broken = world
        // This train ID has never been issued.
        broken.spacingAllowances[TrainID(rawValue: 99)] = SpacingAllowance(left: 1, stop: 0, cycle: 0)
        for _ in 1...5 {
            XCTAssertThrowsError(try library.saveAutosaveSlot(broken, news: NewsLog(), at: Date())) {
                XCTAssertEqual($0 as? SaveError, .damaged)
            }
        }
        XCTAssertEqual(try snapshot(), before)
        let write = try library.saveAutosaveSlot(world, at: Date())
        XCTAssertEqual(write.entry.id, "autosave-6.json")
        XCTAssertEqual(write.removed, ["autosave-1.json"])
        XCTAssertEqual(library.autosaves().count, 5)
        XCTAssertEqual(try library.load(write.entry), world)
    }

    private func appFile(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/" + path), encoding: .utf8)
    }

    func testLocationPurposeAndFallback() throws {
        let project = try appFile("project.yml")
        for (locale, purpose, privacy, old) in [
            ("en", "center the starting map area near you", "does not store or upload your precise location", "not sent anywhere"),
            ("zh-Hant", "地圖起始區域的中心移到你附近", "不會儲存或上傳你的精確位置", "不會傳到任何地方"),
            ("ja", "開始エリアの中心を現在地付近", "正確な位置情報を保存したりアップロードしたりしません", "どこにも送信")
        ] {
            let strings = try appFile("Resources/\(locale).lproj/InfoPlist.strings")
            let key = "NSLocationWhenInUseUsageDescription"
            let line = try XCTUnwrap(strings.split(separator: "\n").first { $0.contains(key) })
            XCTAssertTrue(line.contains(purpose))
            XCTAssertTrue(line.contains(privacy))
            XCTAssertFalse(line.contains(old))
            XCTAssertFalse(project.contains(old))
            if locale == "en" {
                let value = try XCTUnwrap(line.split(separator: "\"").dropFirst(2).first)
                XCTAssertTrue(project.contains("INFOPLIST_KEY_\(key): \(value)"))
            }
        }
    }

    func testWebInspectorRequiresDebug() throws {
        let lines = try appFile("Views/CityView3D.swift").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let index = try XCTUnwrap(lines.firstIndex(of: "view.isInspectable = true"))
        XCTAssertEqual(lines.filter { $0.contains("isInspectable") }.count, 1)
        XCTAssertEqual(lines.prefix(index).last, "#if DEBUG")
        XCTAssertEqual(lines.dropFirst(index + 1).first, "#endif")
    }
}
