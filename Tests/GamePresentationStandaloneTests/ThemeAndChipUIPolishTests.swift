import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1945: the chips under the status pill follow the player's text
/// size, and the last buttons under 44 points (the station master's title, a
/// layer legend's title row and its play button) take a finger's 44 without
/// lying over a neighbour. The app's target does not build on Linux, so
/// these read its source.
final class ThemeAndChipUIPolishTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(name), encoding: .utf8)
    }

    private func block(from opening: String, to closing: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let end = try XCTUnwrap(text.range(of: closing, range: start.upperBound..<text.endIndex), closing)
        return String(text[start.lowerBound..<end.lowerBound])
    }

    /// The number a `static let name: CGFloat = …` is set to.
    private func constant(_ name: String, in text: String) throws -> Double {
        let pattern = try NSRegularExpression(pattern: "static let \(name): CGFloat = ([0-9.]+)\n")
        let match = try XCTUnwrap(pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), name)
        return try XCTUnwrap(Double(text[Range(match.range(at: 1), in: text)!]))
    }

    // MARK: - Dynamic Type

    func testTheChipsHaveNoFixedTextSize() throws {
        let fixed = try NSRegularExpression(pattern: #"\.system\(size:\s*[0-9]"#)
        for name in ["NextStepChip.swift", "NightSkipChip.swift", "MapQuickLayerStrip.swift"] {
            let text = try source(name)
            XCTAssertEqual(fixed.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)), 0, name)
        }
        let strip = try source("MapQuickLayerStrip.swift")
        XCTAssertTrue(strip.contains("@ScaledMetric(relativeTo: .caption2) private var symbolSize: CGFloat = 14"))
    }

    /// The row they stand in is measured for xxxLarge at most; the night
    /// skip had no limit and grew to the window's, AX3.
    func testTheChipsStopGrowingAtXXXLarge() throws {
        let limit = ".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"
        XCTAssertTrue(try source("NextStepChip.swift").contains(limit))
        XCTAssertTrue(try source("NightSkipChip.swift").contains(limit))
        // The strip's is where it stands, so its scaled sizes keep to it.
        let strip = try block(from: "MapQuickLayerStrip(language:", to: "if row.showsNextStep", in: source("ContentView.swift"))
        XCTAssertTrue(strip.contains(limit))
    }

    /// Larger words make a layer's button taller, never wider than the
    /// width ``MapTopRow`` lays the row out for.
    func testALayersButtonGrowsInHeightAlone() throws {
        let cell = try block(from: "private func cell(", to: "private func store(", in: source("MapQuickLayerStrip.swift"))
        XCTAssertTrue(cell.contains(".frame(width: CGFloat(MapTopRow.cellWidth))"))
        XCTAssertTrue(cell.contains(".frame(minHeight: 44)"))
        XCTAssertTrue(cell.contains(".minimumScaleFactor(0.6)"))
        XCTAssertTrue(cell.contains(".frame(height: nameHeight)"), "every button as tall as the next")
        XCTAssertFalse(cell.contains("height: 44)\n        .background"), "a fixed height cuts large words off")
    }

    // MARK: - 44 points

    func testTheStationMastersTitleTakesAFinger() throws {
        let text = try source("StationMasterView.swift")
        let height = try constant("titleHeight", in: text), reach = try constant("titleReach", in: text)
        XCTAssertGreaterThanOrEqual(height + reach, 44)
        // Under it: the 2D map's margin and the 6 points over the credits;
        // the 3D map's 8 over the dock and the dock's 4 of padding.
        XCTAssertLessThanOrEqual(reach, HUDMargins.edge + 6)
        XCTAssertLessThanOrEqual(reach, 8 + 4)
        XCTAssertTrue(text.contains("static let standingHeight: CGFloat = avatarSize + titleHeight\n"))
        // Under the avatar, not over its foot.
        XCTAssertTrue(text.contains("VStack(spacing: 0) {\n            Button {\n                if storyBeat != nil {"))
        let badge = try block(from: "private func titleBadge(", to: "private func go(", in: text)
        XCTAssertTrue(badge.contains(".frame(minWidth: 44, minHeight: Self.titleHeight)"))
        XCTAssertTrue(badge.contains(".buttonStyle(TouchBelowButtonStyle(reach: Self.titleReach))"))
    }

    func testTheLegendsButtonsTakeAFingerSideBySide() throws {
        let text = try source("PopulationLegendView.swift")
        XCTAssertFalse(text.contains("width: 28, height: 28"))
        let row = try block(from: "HStack(spacing: 0) {\n                Button {", to: "action: { titleHeight = $0 }", in: text)
        XCTAssertEqual(row.components(separatedBy: ".frame(width: 44, height: 44)").count - 1, 2, "about and close")
        XCTAssertTrue(row.contains(".frame(minWidth: 44, minHeight: 44, alignment: .leading)"), "the title")
        // Laid out at their touched size: nothing shrinks a button back
        // under its neighbour.
        XCTAssertFalse(row.contains(".padding(-"))
        let timeline = try block(from: "private var timeline: some View {", to: "\n}\n", in: text)
        XCTAssertTrue(timeline.contains(".frame(width: 44, height: 44)"), "play")
    }

    /// The title row stands over the content, not on it, in the least
    /// height a legend is given.
    func testTheLeastLegendHoldsItsTitleRowAndColourBar() throws {
        let margin = try constant("margin", in: source("PopulationLegendView.swift"))
        let least = HUDMargins.legendMaximumHeight(mapHeight: 0, top: 0, bottom: 0, buttons: false)
        XCTAssertLessThanOrEqual(44 + 12 + margin, least)
    }
}
