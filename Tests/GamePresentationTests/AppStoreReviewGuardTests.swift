import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1423: what the build sent for App Review must not show, read
/// from the app's own source, which no Linux test can build: `TestBuild`
/// is decided when the app is compiled, the settings' 3D section and the
/// new game's map option are named for what they are, and the three
/// sentences that carried English into Japanese no longer do. What
/// GamePresentation itself says is tested where it is written
/// (`ProblemReportTests`, `LanguageChoiceTests`, `NewGameChoiceTests`,
/// `OverseasStartLandTests`).
final class AppStoreReviewGuardTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    private func appSources() throws -> [(path: String, text: String)] {
        let base = Self.root.appendingPathComponent("RailwayGameApp")
        let files = try XCTUnwrap(FileManager.default.enumerator(atPath: base.path))
            .compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }.sorted()
        XCTAssertGreaterThan(files.count, 50, "the app's sources were found")
        return try files.map { ($0, try String(contentsOf: base.appendingPathComponent($0), encoding: .utf8)) }
    }

    /// `TestBuild.isTest` is true only under `DEBUG` or `TEST_SWITCHES`,
    /// and nothing in the app asks the device which receipt it holds: the
    /// reviewers' devices hold the same sandbox receipt a tester's does,
    /// so that question showed them the Testing section and let the
    /// hidden demo mode be found.
    func testATestBuildIsDecidedWhenTheAppIsCompiled() throws {
        let settings = try source("RailwayGameApp/Views/SettingsView.swift")
        let start = try XCTUnwrap(settings.range(of: "enum TestBuild {"))
        let end = try XCTUnwrap(settings.range(of: "\n}\n", range: start.upperBound..<settings.endIndex))
        let body = settings[start.upperBound..<end.lowerBound]
        let lines = body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(lines, [
            "static let isTest: Bool = {",
            "#if DEBUG || TEST_SWITCHES",
            "return true",
            "#else",
            "return false",
            "#endif",
            "}()",
        ])
        for (path, text) in try appSources() {
            for asked in ["sandboxReceipt", "appStoreReceiptURL", "ReceiptLocating"] {
                XCTAssertFalse(text.contains(asked), "\(path) asks the device: \(asked)")
            }
        }
    }

    /// The project defines `TEST_SWITCHES` in no configuration, so the
    /// Release build, the one archived for the App Store, has none; a
    /// build for testers adds it on purpose.
    func testTheProjectDefinesNoTestSwitches() throws {
        for path in ["RailwayGameApp/project.yml", "RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj"] {
            XCTAssertFalse(try source(path).contains("TEST_SWITCHES"), path)
        }
    }

    /// The settings' 3D section is the 3D City Showcase in all three
    /// languages, and neither its title nor its note calls it a preview,
    /// a first look or a sample.
    func testTheSettings3DSectionIsAShowcaseNotAPreview() throws {
        let settings = try source("RailwayGameApp/Views/SettingsView.swift")
        XCTAssertTrue(settings.contains(#"language.text("3D City Showcase", "3D 城市展示")"#))
        XCTAssertEqual(DisplayLanguage.japanese.text("3D City Showcase", "3D 城市展示"), "3D都市ショーケース")
        for gone in [#""Preview""#, "搶先看", "示範", "A first look", "sample scene"] {
            XCTAssertFalse(settings.contains(gone), gone)
        }
        let note = "A 3D city to look round: the real buildings, roads and parks around Kaohsiung and Taichung Stations, with TRA trains on the viaduct at Taichung. It is a scene of its own, apart from your game, and needs the internet. Drag to move, pinch to zoom, two fingers to turn."
        XCTAssertTrue(settings.contains("\"\(note)\""))
        let japanese = TranslationTable.japanese.translate(note)
        XCTAssertTrue(japanese.hasPrefix("3D都市ショーケース："), japanese)
        for gone in ["プレビュー", "お試し", "サンプル", "デモ", "テスト"] {
            XCTAssertFalse(japanese.contains(gone), "\(gone): \(japanese)")
        }
        // The sentences they replaced are gone from the table too.
        XCTAssertFalse(TranslationTable.japanese.has("Preview"))
    }

    /// The new game's map option says what pays for the map, the game's
    /// own funds, in all three languages; "buy the map" read as a
    /// purchase with real money.
    func testTheMapOptionSaysGameFundsInThreeLanguages() throws {
        let options = try source("RailwayGameApp/Views/NewGameOptionsView.swift")
        XCTAssertTrue(options.contains(#"Toggle(language.text("Expand the map with game funds", "用遊戲資金擴建地圖"), isOn: toggle(\.buysMap))"#))
        XCTAssertEqual(DisplayLanguage.english.text("Expand the map with game funds", "用遊戲資金擴建地圖"), "Expand the map with game funds")
        XCTAssertEqual(DisplayLanguage.traditionalChinese.text("Expand the map with game funds", "用遊戲資金擴建地圖"), "用遊戲資金擴建地圖")
        XCTAssertEqual(DisplayLanguage.japanese.text("Expand the map with game funds", "用遊戲資金擴建地圖"), "ゲーム内資金で地図を拡張")
        for gone in ["Buy the map tile by tile", "分區購買", "Buying the map applies"] {
            XCTAssertFalse(options.contains(gone), gone)
        }
        XCTAssertFalse(TranslationTable.japanese.has("Buy the map tile by tile"), "the sentence it replaced is gone from the table")
        let note = "Materials (realistic rules only): towns need them to grow. Outside connections: riders arrive from beyond the map's edge. Transfers (real-world maps): a station within 450 m of a real station gets riders changing from the real trains. Expanding the map with game funds applies to a blank map; real-world maps decide for themselves."
        XCTAssertTrue(options.contains("\"\(note)\""))
        XCTAssertTrue(TranslationTable.japanese.translate(note).contains("ゲーム内資金での地図の拡張"))
    }

    /// VoiceOver reads a folded tutorial card's title in the language
    /// shown: the label asked for the step's English title inside the
    /// English sentence, which Japanese then read out in English.
    func testTheFoldedTutorialCardIsReadInTheLanguageShown() throws {
        let overlay = try source("RailwayGameApp/Views/TutorialOverlay.swift")
        XCTAssertTrue(overlay.contains(#""Show Tutorial: \(tutorial.step.title(in: session.language))""#))
        XCTAssertTrue(overlay.contains(#""展開教學：\(tutorial.step.title(in: session.language))""#))
        XCTAssertFalse(overlay.contains("step.title(in: .english)"))
        // What the label then says, for a step of the tutorial.
        let step = try XCTUnwrap(Tutorial.standardSteps.first)
        let title = step.title(in: .japanese)
        XCTAssertNotEqual(title, step.title(in: .english), "the step has a Japanese title")
        XCTAssertEqual(DisplayLanguage.japanese.text("Show Tutorial: \(title)", "展開教學：\(title)"), "チュートリアルを表示：\(title)")
    }

    /// The photo library prompt in Japanese names the Photos app in
    /// brackets, 「写真」, apart from the pictures it saves.
    func testThePhotoPromptNamesThePhotosAppInJapanese() throws {
        let strings = try source("RailwayGameApp/Resources/ja.lproj/InfoPlist.strings")
        XCTAssertTrue(strings.contains(#""NSPhotoLibraryAddUsageDescription" = "保存を選んだときに、ポストカードや鉄道の写真を「写真」に保存します。";"#))
        XCTAssertFalse(strings.contains("写真を写真に保存"))
    }
}
