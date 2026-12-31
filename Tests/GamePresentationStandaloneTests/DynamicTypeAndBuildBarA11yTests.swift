import Foundation
import XCTest

/// Decision 1760: the small informational labels follow Dynamic Type from
/// 11 pt up, the quick-layer tiles show their name in the large content
/// viewer, and every control of the 3D build bar takes a 44 pt finger.
/// The app does not build on Linux, so these read its source.
final class DynamicTypeAndBuildBarA11yTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    private func trimmedLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The lines right after the first line equal to `anchor`.
    private func lines(after anchor: String, in text: String, count: Int = 5) throws -> ArraySlice<String> {
        let all = trimmedLines(text)
        let index = try XCTUnwrap(all.firstIndex(of: anchor), anchor)
        return all[(index + 1)..<min(index + 1 + count, all.count)]
    }

    // MARK: - Dynamic Type

    func testNoFixedNineOrTenPointTextInTheFourViews() throws {
        for path in [
            "RailwayGameApp/Views/TrainRosterView.swift",
            "RailwayGameApp/Views/NetworkControls.swift",
            "RailwayGameApp/Views/MapQuickLayerStrip.swift",
        ] {
            let text = try source(path)
            for fixed in [".font(.system(size: 9)", ".font(.system(size: 9.5", ".font(.system(size: 10)", ".font(.system(size: 9).monospacedDigit()"] {
                XCTAssertFalse(text.contains(fixed), "\(path) still has \(fixed)")
            }
        }
        // The inspector keeps 9 pt only for the symbols inside its status
        // capsules, never for text.
        let inspector = try source("RailwayGameApp/Views/InspectorView.swift")
        XCTAssertFalse(inspector.contains(".font(.system(size: 10)"))
        XCTAssertFalse(inspector.contains(".font(.system(size: 9))"))
    }

    func testTheDispatchNoteWrapsAtCaptionSize() throws {
        let next = try lines(after: "Text(verbatim: note)", in: try source("RailwayGameApp/Views/TrainRosterView.swift"))
        XCTAssertTrue(next.contains(".font(.caption2)"))
        XCTAssertTrue(next.contains(".lineLimit(2)"))
    }

    func testTheTrainCardsStatTitlesScale() throws {
        let text = try source("RailwayGameApp/Views/InspectorView.swift")
        let start = try XCTUnwrap(text.range(of: "private func stat(_ title: String, _ value: String"))
        let next = try lines(after: "Text(verbatim: title)", in: String(text[start.lowerBound...]))
        XCTAssertTrue(next.contains(".font(.caption2)"))
        XCTAssertTrue(next.contains { $0.hasPrefix(".minimumScaleFactor(") })
    }

    func testTheLongSectionsFiguresScale() throws {
        let text = try source("RailwayGameApp/Views/NetworkControls.swift")
        XCTAssertGreaterThanOrEqual(text.components(separatedBy: ".font(.caption2.monospacedDigit())").count - 1, 2)
    }

    func testTheQuickLayerTilesShowTheLargeContentViewer() throws {
        let text = try source("RailwayGameApp/Views/MapQuickLayerStrip.swift")
        XCTAssertTrue(text.contains(".font(.caption2.weight(.bold))"))
        XCTAssertTrue(text.contains(".accessibilityShowsLargeContentViewer {"))
        XCTAssertTrue(text.contains("Label(title, systemImage: symbol)"))
    }

    // MARK: - 3D build bar

    private func buildBar() throws -> [String] {
        let text = try source("RailwayGameApp/Views/Map3D/Map3DOverlayViews.swift")
        let start = try XCTUnwrap(text.range(of: "struct Map3DBuildBar: View {"))
        let end = try XCTUnwrap(text.range(of: "final class Map3DTransitMarkState", range: start.upperBound..<text.endIndex))
        return trimmedLines(String(text[start.lowerBound..<end.lowerBound]))
    }

    func testTheBuildBarTakesTwoRowsAtAccessibilitySizes() throws {
        let bar = try buildBar()
        XCTAssertTrue(bar.contains("@Environment(\\.dynamicTypeSize) private var dynamicTypeSize"))
        XCTAssertTrue(bar.contains("if dynamicTypeSize.isAccessibilitySize {"))
    }

    func testEveryRoundButtonHasA44PointHitArea() throws {
        let bar = try buildBar()
        let round = bar.indices.filter { bar[$0] == ".frame(width: 34, height: 34)" || bar[$0] == ".frame(width: 30, height: 30)" }
        XCTAssertGreaterThanOrEqual(round.count, 5)
        for index in round {
            XCTAssertTrue(bar[(index + 1)..<min(index + 4, bar.count)].contains(".frame(minWidth: 44, minHeight: 44)"), "build bar line \(index)")
        }
    }

    func testThePillsAndMenusHaveA44PointHitArea() throws {
        let bar = try buildBar()
        // A pill or menu drawn 30 or 34 pt high is framed 44 pt high
        // within the next few lines.
        let short = bar.indices.filter { bar[$0] == ".frame(minHeight: 30)" || bar[$0] == ".frame(minHeight: 34)" }
        XCTAssertGreaterThanOrEqual(short.count, 4)
        for index in short {
            XCTAssertTrue(bar[(index + 1)..<min(index + 4, bar.count)].contains(".frame(minHeight: 44)"), "build bar line \(index)")
        }
    }

    func testTheHeightSteppersAre44PointsHigh() throws {
        let bar = try buildBar()
        XCTAssertFalse(bar.contains(".frame(width: 24, height: 34)"))
        XCTAssertEqual(bar.filter { $0 == ".frame(width: 32, height: 44)" }.count, 2)
    }

    // MARK: - 3D manage dock (decision 1833)

    private func manageDock() throws -> [String] {
        let text = try source("RailwayGameApp/Views/Map3D/Map3DOverlayViews.swift")
        let start = try XCTUnwrap(text.range(of: "struct Map3DManageDock: View {"))
        let end = try XCTUnwrap(text.range(of: "struct Map3DBuildBar: View {", range: start.upperBound..<text.endIndex))
        return trimmedLines(String(text[start.lowerBound..<end.lowerBound]))
    }

    func testTheManageDockButtonsHaveA44PointHitArea() throws {
        let dock = try manageDock()
        XCTAssertFalse(dock.contains(".frame(minHeight: 38)"), "Map3DManageDock buttons must not stay below 44 pt")
        XCTAssertTrue(dock.contains(".frame(minHeight: 44)"), "Map3DManageDock buttons must meet the 44 pt touch target")
    }
}
