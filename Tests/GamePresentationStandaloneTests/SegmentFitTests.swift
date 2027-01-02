import Foundation
import XCTest
@testable import GamePresentation

/// Decision 2572: no choice of a segmented picker is cut, as the Android
/// app's `segmentWidths` tests hold.
final class SegmentFitTests: XCTestCase {
    private func widths(_ labels: [String]) -> [Double] {
        labels.map { $0.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 13 : 7.6) } }
    }

    private func arrange(_ labels: [String], _ available: Double, large: Bool = false) -> SegmentFit.Arrangement {
        SegmentFit.arrange(labels: widths(labels), available: available, isAccessibilitySize: large)
    }

    func testARowOnlyWhereEveryLabelFitsItsShare() {
        XCTAssertEqual(SegmentFit.arrange(labels: [84, 20, 20], available: 300, isAccessibilitySize: false), .row, "exactly full")
        XCTAssertEqual(SegmentFit.arrange(labels: [85, 20, 20], available: 300, isAccessibilitySize: false), .stacked, "one is too long")
        XCTAssertEqual(SegmentFit.arrange(labels: [85], available: 0, isAccessibilitySize: false), .row, "not measured yet")
        XCTAssertEqual(SegmentFit.arrange(labels: [], available: 300, isAccessibilitySize: true), .row)
        XCTAssertEqual(SegmentFit.arrange(labels: [10, 10], available: 300, isAccessibilitySize: true), .stacked)
    }

    /// The new game's choices in a phone's form, in the three languages the
    /// app speaks: a row holds them, or they are stacked.
    func testTheNewGamesChoicesAreNeverCut() {
        for language in DisplayLanguage.allCases {
            for labels in [
                NewGameOptions.Difficulty.allCases.map { $0.title(in: language) },
                NewGameRules.allCases.map { $0.title(in: language) },
                NewGameOptions.Funds.allCases.map { $0.title(in: language) },
                NewGameOptions.Disruption.allCases.map { $0.title(in: language) },
                NewGameOptions.Ground.allCases.map { $0.title(in: language) },
                FerryCollection.Page.allCases.map { $0.title(in: language) },
            ] {
                for form in [248.0, 303, 536] where arrange(labels, form) == .row {
                    for width in widths(labels) { XCTAssertLessThanOrEqual(width + 16, form / Double(labels.count), "\(labels)") }
                }
                XCTAssertEqual(arrange(labels, 303, large: true), .stacked)
            }
        }
    }

    /// Long words in a narrow window: Finnish (the app has Finnish names, not
    /// a Finnish interface) and Japanese.
    func testLongLanguagesAreStackedInANarrowWindow() {
        XCTAssertEqual(arrange(["Automaattinen", "Virransäästö", "Korkea laatu", "Pois käytöstä"], 303), .stacked)
        XCTAssertEqual(arrange(["自動（おすすめ）", "バッテリー節約", "高画質", "オフ"], 303), .stacked)
        XCTAssertEqual(arrange(["自動", "省電", "高", "關"], 303), .row)
    }

    /// The screens that can be narrow use the picker that fits.
    func testTheScreensUseIt() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("RailwayGameApp/Views")
        for (file, least) in [("SettingsView.swift", 1), ("NewGameOptionsView.swift", 5), ("EconomyPanel.swift", 1),
                              ("RealLineAcquisitionCards.swift", 2), ("InspectorView.swift", 1), ("MelodyWorkshopView.swift", 2),
                              ("Map3D/TrainShowcaseScreen.swift", 1)] {
            let text = try String(contentsOf: views.appendingPathComponent(file), encoding: .utf8)
            XCTAssertGreaterThanOrEqual(text.components(separatedBy: "FittingSegments(").count - 1, least, file)
        }
    }
}
