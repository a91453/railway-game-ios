import Foundation
import XCTest

/// Decision 1403: the screens of decisions 1310–1319 in a narrow window
/// (a phone on its side, an iPad's narrowest Split View) and at the
/// accessibility text sizes, and the Airport Express's row in the list of
/// lines for sale. The app's target does not build on Linux, so this reads
/// `Map3DPhotoSettings`, `MapAlertBubbles`, `LineProfileSheet`,
/// `MapBuildQuoteStrip`, `JourneyFeelSection` and `Map3DDriveFigures` as
/// text.
final class NarrowWindowLayoutSourceTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    /// The body of `func name(` within `text`, to the first closing brace
    /// at its own indentation.
    private func function(_ name: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "func \(name)("), name)
        let line = text[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(line.prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), name)
        return String(text[start.lowerBound..<end.upperBound])
    }

    /// The text of the declaration opened by `opening` (a line at the
    /// file's top level) to its closing brace in the first column.
    private func type(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    /// Decision 1641 keeps all six controls in one scrollable row.
    func testThePhotoModeMenusScrollWhereARowDoesNotFit() throws {
        let settings = try type("private struct Map3DPhotoSettings: View {", in: source("Map3D/Map3DPhotoMode.swift"))
        XCTAssertTrue(settings.contains("ScrollView(.horizontal, showsIndicators: false) {"))
        XCTAssertFalse(settings.contains("ViewThatFits("))
        XCTAssertTrue(settings.contains("HStack(spacing: 8) { controls(light) }"))
        XCTAssertFalse(settings.contains("VStack(spacing: 8) { controls(light) }"))
        // Decision 1913: the row is wider than the 420 points the spots and
        // the shutter keep to, and its ends stand clear of the edge, so a
        // phone held sideways does not cut the last button off. Decision
        // 2315: 600 points before the exposure's three buttons joined it.
        XCTAssertTrue(settings.contains(".contentMargins(.horizontal, 4, for: .scrollContent)"))
        XCTAssertTrue(settings.contains("private static let rowWidth: CGFloat = 680"))
        XCTAssertTrue(settings.contains(".frame(maxWidth: Self.rowWidth)"))
        let bar = try type("struct Map3DPhotoBar: View {", in: source("Map3D/Map3DPhotoMode.swift"))
        XCTAssertFalse(bar.contains(".frame(maxWidth: 420)"), "nothing round the row narrows it")
        XCTAssertEqual(bar.components(separatedBy: ".frame(maxWidth: Self.controlsWidth)").count - 1, 2, "the spots and the shutter's row")
        let controls = try function("controls", in: settings)
        for identifier in ["map3D.photoMode.light", "map3D.photoMode.lens", "map3D.photoMode.style", "map3D.photoMode.isoTurn", "map3D.photoMode.cutaway", "map3D.photoMode.cancel"] {
            XCTAssertTrue(controls.contains("\"\(identifier)\""), identifier)
        }
    }

    /// Decision 1312's list: sized by ``MapAlertListLayout``, not 280
    /// points whatever the window, and its rows not cut at the largest
    /// sizes.
    func testTheAlertListFitsTheWindowAndItsRowsWrap() throws {
        let text = try source("MapAlertBubbles.swift")
        XCTAssertFalse(text.contains(".frame(width: 280"))
        let folded = try function("folded", in: text)
        XCTAssertTrue(folded.contains("MapAlertListLayout.width("))
        XCTAssertTrue(folded.contains("MapAlertListLayout.height("))
        XCTAssertTrue(folded.contains("listContentHeight"))
        let row = try function("row", in: text)
        XCTAssertTrue(row.contains("MapAlertListLayout.rowLineLimit(accessibilitySize: typeSize.isAccessibilitySize)"))
        XCTAssertFalse(row.contains(".lineLimit(1)"))
    }

    /// Decision 1317's legend wraps in its last arrangement.
    func testTheProfileLegendWrapsRatherThanRunsPastTheWindow() throws {
        let key = try function("legendKey", in: source("LinesPanel.swift"))
        XCTAssertTrue(key.contains(".fixedSize(horizontal: false, vertical: true)"))
        XCTAssertFalse(key.contains(".fixedSize()"))
    }

    /// Decision 1311's estimate folds by a touch 44 points high.
    func testTheBuildEstimateTitleIsTouchedOverFortyFourPoints() throws {
        let card = try function("card", in: source("MapConstructionHUD.swift"))
        XCTAssertFalse(card.contains("minHeight: 32"))
        XCTAssertTrue(card.contains(".frame(minHeight: 44)"))
    }

    /// Decision 1316's delay choice is a menu at the accessibility sizes.
    func testTheDelayChoiceIsAMenuAtTheLargestSizes() throws {
        let text = try source("NetworkFlowSheet.swift")
        let controls = try function("delayControls", in: text)
        XCTAssertTrue(controls.contains("if typeSize.isAccessibilitySize {"))
        XCTAssertTrue(controls.contains(".pickerStyle(.menu)"))
        XCTAssertTrue(controls.contains(".pickerStyle(.segmented)"))
        XCTAssertTrue(try function("delayOnPicker", in: text).contains("\"journeyFeel.delayOn\""))
    }

    /// Decision 1313's heading: the next stop's name shrinks, then wraps,
    /// before it is cut.
    func testTheDrivingHeadingKeepsTheStopName() throws {
        let figures = try type("private struct Map3DDriveFigures: View {", in: source("Map3D/Map3DDriveControls.swift"))
        XCTAssertTrue(figures.contains(".lineLimit(typeSize.isAccessibilitySize ? 2 : 1)"))
        XCTAssertTrue(figures.contains(".minimumScaleFactor(0.75)"))
    }

    /// The Airport Express's row says it shares track; the card keeps
    /// decision 1351's note.
    func testTheListOfLinesForSaleShowsTheSharedTrackNote() throws {
        let section = try XCTUnwrap(try source("LinesPanel.swift").components(separatedBy: "private var buyableLinesSection").dropFirst().first)
        XCTAssertTrue(section.prefix(4_000).contains("listing.sharedTrackNote(in: session.language)"))
        XCTAssertTrue(try source("RealLineAcquisitionCards.swift").contains("bundle.corridorNoteText(blockSections:"))
    }
}
