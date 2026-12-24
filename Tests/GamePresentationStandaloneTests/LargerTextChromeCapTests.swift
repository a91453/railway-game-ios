import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1775: 2D content cards and side panels scale up to AX3 while the
/// map and outer chrome stay clamped at xxxLarge with Large Content Viewer
/// previews, and the remaining 8–10 pt informational labels follow Dynamic Type.
/// The app target does not compile on Linux, so these verify its source directly.
final class LargerTextChromeCapTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    private func block(startingWith opening: String, endingBefore closing: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let end = try XCTUnwrap(text.range(of: closing, range: start.upperBound..<text.endIndex), closing)
        return String(text[start.lowerBound..<end.lowerBound])
    }

    // MARK: - P1-5: AX3 outer cap + xxxLarge chrome caps + Large Content Viewer

    func testContentViewScalesToAX3WhileOuterChromeClampsToXXXLarge() throws {
        let contentView = try source("RailwayGameApp/Views/ContentView.swift")
        XCTAssertTrue(contentView.contains(".dynamicTypeSize(...DynamicTypeSize.accessibility3)"))

        let mapBlock = try block(
            startingWith: "private var map: some View {",
            endingBefore: "private struct MapTutorialTarget: View {",
            in: contentView
        )
        XCTAssertTrue(mapBlock.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"), "map view must stay clamped at xxxLarge")

        let toggleBlock = try block(
            startingWith: "private struct ControlDetailsToggle: View {",
            endingBefore: "private struct StatusPill: View {",
            in: contentView
        )
        XCTAssertTrue(toggleBlock.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"), "ControlDetailsToggle must clamp at xxxLarge")
        XCTAssertTrue(toggleBlock.contains(".accessibilityShowsLargeContentViewer {"), "ControlDetailsToggle must offer Large Content Viewer")

        let pillBlock = try block(
            startingWith: "private struct StatusPill: View {",
            endingBefore: "struct HUDHairline<S: Shape>: View {",
            in: contentView
        )
        XCTAssertTrue(pillBlock.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"), "StatusPill must clamp at xxxLarge")

        let dockBlock = try block(
            startingWith: "private struct ControlDock: View {",
            endingBefore: "private struct ToolsColumn: View {",
            in: contentView
        )
        XCTAssertTrue(dockBlock.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"), "ControlDock must clamp at xxxLarge")

        let columnBlock = try block(
            startingWith: "private struct ToolsColumn: View {",
            endingBefore: "private func groups(compact: Bool)",
            in: contentView
        )
        XCTAssertTrue(columnBlock.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"), "ToolsColumn must clamp at xxxLarge")

        let quickLayerBlock = try block(
            startingWith: "MapQuickLayerStrip(language: session.language",
            endingBefore: "if row.showsNextStep",
            in: contentView
        )
        XCTAssertTrue(quickLayerBlock.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"), "MapQuickLayerStrip call site must clamp at xxxLarge")

        let stationMasterBlock = try block(
            startingWith: "StationMasterCorner(",
            endingBefore: ".padding(.leading, beside + margin)",
            in: contentView
        )
        XCTAssertTrue(stationMasterBlock.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"), "StationMasterCorner call site must clamp at xxxLarge")
    }

    func testOuterChromeControlsShowTheLargeContentViewer() throws {
        let controlPanel = try source("RailwayGameApp/Views/ControlPanel.swift")
        let tabLabelBlock = try block(
            startingWith: "struct TabLabel: View {",
            endingBefore: "struct ToolColumnStyle: Equatable {",
            in: controlPanel
        )
        XCTAssertTrue(tabLabelBlock.contains(".accessibilityShowsLargeContentViewer {"))
        XCTAssertTrue(tabLabelBlock.contains("Label(title, systemImage: systemImage)"))

        let hudView = try source("RailwayGameApp/Views/HUDView.swift")
        let hudViewerCount = hudView.components(separatedBy: ".accessibilityShowsLargeContentViewer {").count - 1
        XCTAssertGreaterThanOrEqual(hudViewerCount, 4, "HUDView must provide Large Content Viewer for pause, requests, sights, and news")

        let stationMaster = try source("RailwayGameApp/Views/StationMasterView.swift")
        let badgeBlock = try block(
            startingWith: "private func titleBadge(_ title: StationMasterTitle) -> some View {",
            endingBefore: "private func go(_ destination: StationMasterAdvice.Destination?)",
            in: stationMaster
        )
        XCTAssertTrue(badgeBlock.contains(".accessibilityShowsLargeContentViewer {"))
    }

    // MARK: - Decision 1904: the track card's upgrade stays in view at AX sizes

    /// The full lane's recording (iPhone on its side, AccessibilityXL): the
    /// picked track's words took some 230 points, the whole card, and Make
    /// double track stood below its edge.
    func testTheTrackCardPinsItsUpgradeUnderWordsThatFillTheCard() {
        for foot in [64.0, 96, 128] {
            XCTAssertEqual(DetailsCardLayout.layout(head: 240, foot: foot, maxHeight: 230, current: nil), .footPinned)
            XCTAssertEqual(DetailsCardLayout.layout(head: 240, foot: foot, maxHeight: 230, current: .pinned), .footPinned)
        }
    }

    func testTheTrackUpgradeIsTheCardsFootOnlyAtAccessibilitySizesOnAPhoneOnItsSide() throws {
        let contentView = try source("RailwayGameApp/Views/ContentView.swift")
        let card = try block(
            startingWith: "private struct DetailsCard: View {", endingBefore: "enum AutomatedRun {", in: contentView
        )
        XCTAssertTrue(card.contains("ControlPanel.showsAction(session) || hasTrackUpgradeFoot"))
        XCTAssertTrue(card.contains(
            "dynamicTypeSize.isAccessibilitySize && verticalSizeClass == .compact && TrackUpgradeControls.shows(session)"
        ))
        // The inspector above leaves out exactly what the foot shows.
        XCTAssertTrue(card.contains(".environment(\\.trackUpgradeInFoot, hasTrackUpgradeFoot)"))
        let inspector = try source("RailwayGameApp/Views/InspectorView.swift")
        XCTAssertTrue(inspector.contains("if !trackUpgradeInFoot {"))
    }

    func testTheTrackCardsButtonsGrowWithTheirWords() throws {
        let inspector = try source("RailwayGameApp/Views/InspectorView.swift")
        let start = try XCTUnwrap(inspector.range(of: "private struct TrackCardButton: View {"))
        let button = try block(
            startingWith: "Button(action: action) {", endingBefore: ".accessibilityIdentifier(id)",
            in: String(inspector[start.lowerBound...])
        )
        XCTAssertTrue(button.contains(".frame(minHeight: 30)"))
        XCTAssertFalse(button.contains(".frame(height:"), "A fixed height cuts large words off")
    }

    // MARK: - P2-12: Dynamic Type for the remaining 8–10 pt text labels

    func testNoFixedEightNineOrTenPointTextInTheUpdatedViews() throws {
        let fixedSmallFont = try NSRegularExpression(pattern: #"\.font\(\.system\(size:\s*(?:8|9|10)\b"#)
        for path in [
            "RailwayGameApp/Views/PopulationLegendView.swift",
            "RailwayGameApp/Views/PromotionLineView.swift",
            "RailwayGameApp/Views/StationMasterView.swift",
            "RailwayGameApp/Views/HUDView.swift",
        ] {
            let text = try source(path)
            let range = NSRange(text.startIndex..., in: text)
            let matches = fixedSmallFont.matches(in: text, range: range)
            XCTAssertEqual(matches.count, 0, "\(path) still uses a fixed 8–10 pt font")
        }

        let mapArt = try source("RailwayGameApp/Views/MapArt.swift")
        let stationNameBlock = try block(
            startingWith: "private static func stationNameText(_ name: String, signal: Bool) -> Text {",
            endingBefore: "private static func drawOverviewNames(",
            in: mapArt
        )
        XCTAssertFalse(stationNameBlock.contains("size: 9"))
        XCTAssertTrue(stationNameBlock.contains(".font(.caption2.weight(.regular))"))
    }

    func testPromotionLineAndLandValueLegendScaleWithDynamicType() throws {
        let promotion = try source("RailwayGameApp/Views/PromotionLineView.swift")
        XCTAssertTrue(promotion.contains("@ScaledMetric(relativeTo: .caption2) private var height: CGFloat = 44"))
        XCTAssertTrue(promotion.contains("@ScaledMetric(relativeTo: .caption2) private var titleWidth: CGFloat = 80"))
        XCTAssertTrue(promotion.contains("@ScaledMetric(relativeTo: .caption2) private var carWidth: CGFloat = 92"))
        XCTAssertTrue(promotion.contains("@ScaledMetric(relativeTo: .caption2) private var carHeight: CGFloat = 74"))

        let legend = try source("RailwayGameApp/Views/PopulationLegendView.swift")
        let landValueBlock = try block(
            startingWith: "case .landValue:",
            endingBefore: "case .coverage:",
            in: String(legend[try XCTUnwrap(legend.range(of: "private var scale: some View")).lowerBound...])
        )
        XCTAssertTrue(landValueBlock.contains(".font(.caption2.monospacedDigit())"))
        XCTAssertTrue(landValueBlock.contains(".minimumScaleFactor(0.6)"))
        XCTAssertTrue(landValueBlock.contains(".lineLimit(1)"))
        XCTAssertTrue(landValueBlock.contains(".accessibilityValue("))
    }
}
