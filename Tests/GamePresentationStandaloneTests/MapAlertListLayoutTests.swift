@testable import GamePresentation
import XCTest

/// Decision 1403: the map's alert list fits an iPad's narrowest Split View
/// and grows with its rows at the largest text sizes.
final class MapAlertListLayoutTests: XCTestCase {
    func testTheListIsAsWideAsBeforeWhereThereIsRoom() {
        XCTAssertEqual(MapAlertListLayout.width(viewportWidth: 1_024, leadingInset: 0, trailingInset: 0), 280)
        XCTAssertEqual(MapAlertListLayout.width(viewportWidth: 390, leadingInset: 0, trailingInset: 0), 280)
        XCTAssertEqual(MapAlertListLayout.width(viewportWidth: 320, leadingInset: 20, trailingInset: 0), 280)
    }

    /// 280 points beside the map's edge ran past a 320-point window.
    func testTheListStaysInsideANarrowSplitView() {
        for leading in [30.0, 44.0, 60.0] {
            let width = MapAlertListLayout.width(viewportWidth: 320, leadingInset: leading, trailingInset: 0)
            XCTAssertLessThan(width, 280, "\(leading)")
            XCTAssertLessThanOrEqual(leading + MapAlertListLayout.margin + width + MapAlertListLayout.margin, 320, "\(leading)")
        }
        XCTAssertEqual(MapAlertListLayout.width(viewportWidth: 320, leadingInset: 44, trailingInset: 20), 240)
        XCTAssertEqual(MapAlertListLayout.width(viewportWidth: 150, leadingInset: 0, trailingInset: 0), MapAlertListLayout.minimumWidth)
    }

    func testOrdinaryRowsKeepFortyFourPointsAndScrollAfterFive() {
        XCTAssertEqual(MapAlertListLayout.height(rows: 3, measured: nil, availableHeight: 600), 3 * 44 + 8)
        XCTAssertEqual(MapAlertListLayout.height(rows: 10, measured: nil, availableHeight: 600), 5 * 44 + 8)
        XCTAssertEqual(MapAlertListLayout.height(rows: 3, measured: 3 * 44 + 8, availableHeight: 600), 3 * 44 + 8)
        XCTAssertEqual(MapAlertListLayout.height(rows: 2, measured: 0, availableHeight: 600), 2 * 44 + 8, "not yet laid out")
    }

    /// One row of two or three lines at the accessibility sizes shows
    /// whole, not cut to 52 points.
    func testATallRowShowsWhole() {
        XCTAssertEqual(MapAlertListLayout.height(rows: 1, measured: 104, availableHeight: 600), 104)
        XCTAssertEqual(MapAlertListLayout.height(rows: 2, measured: 400, availableHeight: 600), 5 * 44 + 8, "then it scrolls")
    }

    /// A phone on its side leaves less than five rows under the badge.
    func testTheListStaysInsideAShortWindow() {
        XCTAssertEqual(MapAlertListLayout.height(rows: 6, measured: nil, availableHeight: 150), 150)
        XCTAssertEqual(MapAlertListLayout.height(rows: 6, measured: nil, availableHeight: 10), 44 + 8, "one row at least")
    }

    func testRowsWrapOnlyAtTheAccessibilitySizes() {
        XCTAssertEqual(MapAlertListLayout.rowLineLimit(accessibilitySize: false), 1)
        XCTAssertEqual(MapAlertListLayout.rowLineLimit(accessibilitySize: true), 3)
    }
}
