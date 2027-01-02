import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1941: the photo mode, the camera spots, the train garage and
/// the spotted liveries keep AA contrast (4.5:1) in light and dark, touch
/// areas of 44 points, and one button per action. The app's target does not
/// build on Linux, so its views are read as text.
final class PhotoAndShowcaseUIAuditTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    /// The declaration that starts with `opening`, to the first closing
    /// brace at its own indentation.
    private func declaration(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let line = text[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(line.prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    private func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    // MARK: The tick on a spotted livery

    func testTheTickKeepsAAOnEveryLivery() {
        XCTAssertEqual(AirLivery.all.count, 7)
        for livery in AirLivery.all {
            let fill = Int(livery.hexRGB)
            XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(ContrastingMark.rgb(on: fill), fill), 4.5, "livery \(livery.index)")
        }
        // What it replaces: a white tick reached 4.5:1 on the navy alone.
        let white = AirLivery.all.filter { LineBadge.contrastRatio(0xFFFFFF, Int($0.hexRGB)) >= 4.5 }
        XCTAssertEqual(white.map(\.index), [3])
    }

    func testTheTickIsDarkOnPaleFillsAndLightOnDeepOnes() {
        for pale in [0xFFFFFF, 0xF2E6A0, 0xC8CCD0, 0xE28A3A] {
            XCTAssertTrue(ContrastingMark.isDark(on: pale), String(pale, radix: 16))
            XCTAssertEqual(ContrastingMark.rgb(on: pale), 0x000000)
        }
        for deep in [0x000000, 0x2F4470, 0x7A1020, 0x0D766A] {
            XCTAssertFalse(ContrastingMark.isDark(on: deep), String(deep, radix: 16))
            XCTAssertEqual(ContrastingMark.rgb(on: deep), 0xFFFFFF)
        }
    }

    /// Any livery added later, too: 4,096 colours over the whole cube.
    func testTheTickKeepsAAOnAnyFill() {
        for step in 0..<4_096 {
            let fill = ((step >> 8) * 17) << 16 | ((step >> 4 & 0xF) * 17) << 8 | (step & 0xF) * 17
            let ratio = LineBadge.contrastRatio(ContrastingMark.rgb(on: fill), fill)
            if ratio < 4.5 { return XCTFail("\(String(fill, radix: 16)): \(ratio)") }
        }
    }

    func testTheSettingsDrawTheTickInThatColour() throws {
        let section = try declaration("private func spottedLiveriesSection(", in: source("SettingsView.swift"))
        XCTAssertTrue(section.contains("ContrastingMark.isDark(on: Int(livery.hexRGB)) ? Color.black : Color.white"))
        XCTAssertFalse(section.contains(".foregroundStyle(.white)"))
    }

    // MARK: Text on the theme's teal

    func testNothingOnTheTealIsWhite() throws {
        for file in ["Map3D/Map3DPhotoMode.swift", "Map3D/TrainShowcaseScreen.swift"] {
            let text = try source(file)
            XCTAssertFalse(text.contains("Color.white"), file)
            XCTAssertFalse(text.contains("(.white)"), file)
            // docs/UI_THEME.md: the system's prominent style is always white.
            XCTAssertFalse(text.contains(".buttonStyle(.borderedProminent)"), file)
        }
        let chip = try declaration("private func categoryChip(", in: source("Map3D/Map3DPhotoMode.swift"))
        XCTAssertTrue(chip.contains(".foregroundStyle(active ? Theme.onPrimary : Theme.primaryOnTint)"))
        let strip = try declaration("private func dioramaStrip(", in: source("Map3D/TrainShowcaseScreen.swift"))
        XCTAssertTrue(strip.contains("Capsule().fill(selected ? Theme.primary :"))
        XCTAssertTrue(strip.contains(".foregroundStyle(selected ? Theme.onPrimary : Color.primary)"))
    }

    // MARK: Touch areas

    func testTheTourCapsulesFourButtonsAreFortyFourPoints() throws {
        let capsule = try declaration("struct RailDiscoveryTourCapsule: View {", in: source("Map3D/Map3DPhotoMode.swift"))
        XCTAssertEqual(count("Button(action:", in: capsule), 4)
        XCTAssertEqual(count(".frame(width: 44, height: 44)", in: capsule), 4)
        XCTAssertEqual(count(".contentShape(Rectangle())", in: capsule), 4)
        XCTAssertEqual(count(".frame(width:", in: capsule), 4, "no button is smaller")
    }

    func testTheCameraSpotsButtonsAreFortyFourPoints() throws {
        let sheet = try declaration("struct CameraSpotsSheet: View {", in: source("Map3D/Map3DPhotoMode.swift"))
        // Bookmark, Rename and Delete.
        XCTAssertEqual(count(".frame(width: 44, height: 44)", in: sheet), 3)
        XCTAssertFalse(sheet.contains(".frame(width: 32, height: 32)"))
        XCTAssertTrue(try declaration("private func categoryChip(", in: sheet).contains(".frame(minWidth: 44, minHeight: 44)"))
    }

    func testTheDioramasAreTouchedOverFortyFourPoints() throws {
        let strip = try declaration("private func dioramaStrip(", in: source("Map3D/TrainShowcaseScreen.swift"))
        XCTAssertTrue(strip.contains(".frame(minWidth: 44, minHeight: 44)"))
        XCTAssertTrue(strip.contains(".contentShape(Rectangle())"))
    }

    // MARK: One button, one meaning

    /// The UI tests press the badge, so the badge is the one that stays.
    func testTheGaragesTopBarHasOneStoryButton() throws {
        let screen = try source("Map3D/TrainShowcaseScreen.swift")
        let bar = try declaration("private func topBar(", in: screen)
        XCTAssertEqual(count("Button(action: toggleStory)", in: bar), 1)
        XCTAssertTrue(bar.contains("\"trainShowcase.storyBadge\""))
        XCTAssertFalse(screen.contains("\"trainShowcase.story\""))
    }

    func testThePhotoModesResetDoesNotSayCancel() throws {
        let settings = try declaration("private struct Map3DPhotoSettings: View {", in: source("Map3D/Map3DPhotoMode.swift"))
        XCTAssertFalse(settings.contains("text(\"Cancel\""))
        let reset = try XCTUnwrap(settings.range(of: "menuLabel(language.text(\"Reset\", \"重設\"))"))
        XCTAssertTrue(settings[reset.upperBound...].prefix(120).contains("\"map3D.photoMode.cancel\""), "the identifier stays")
        XCTAssertEqual(DisplayLanguage.japanese.text("Reset", "重設"), "リセット")
    }

    func testThePhotoBarStopsAtTheLargestStandardTextSize() throws {
        let bar = try declaration("struct Map3DPhotoBar: View {", in: source("Map3D/Map3DPhotoMode.swift"))
        XCTAssertEqual(count(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)", in: bar), 1)
    }

    // MARK: The weekly comparison

    /// `ui_hygiene_guard.py`'s rule, with the task's handle really cancelled.
    func testTheWeeklyComparisonStopsWithItsCaller() throws {
        let wait = try declaration("private func keptThroughTheWeek(", in: source("Map3D/Map3DSceneStreaming.swift"))
        XCTAssertTrue(wait.contains("withTaskCancellationHandler {"))
        XCTAssertTrue(wait.contains("comparison.cancel()"))
        XCTAssertEqual(count("guard !Task.isCancelled else { return false }", in: wait), 2)
    }
}
