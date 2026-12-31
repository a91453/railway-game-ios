@testable import GamePresentation
import XCTest

/// Decision 1261: the Android version's camera framing shift
/// (`AdaptiveHudPolicyTest.framingShift_offsetsAwayFromPanelAndResetsOnClose`).
final class CameraFramingShiftTests: XCTestCase {
    func testNoPanelKeepsTheSubjectInTheMiddle() {
        XCTAssertEqual(
            CameraFramingShift.shift(layout: .wideDock, panelOpen: false, viewWidth: 1480, panelWidth: 380, rightToLeft: false),
            .none
        )
    }

    func testASidePanelMovesTheSubjectAwayFromIt() {
        let leftToRight = CameraFramingShift.shift(layout: .wideDock, panelOpen: true, viewWidth: 1024, panelWidth: 380, rightToLeft: false)
        XCTAssertLessThan(leftToRight.x, 0)
        XCTAssertEqual(leftToRight.y, 0)
        // (380 + 16) / 1024 × 0.45, as the Android version.
        XCTAssertEqual(leftToRight.x, -(396.0 / 1024 * 0.45), accuracy: 1e-9)
        let rightToLeft = CameraFramingShift.shift(layout: .wideDock, panelOpen: true, viewWidth: 1024, panelWidth: 380, rightToLeft: true)
        XCTAssertEqual(rightToLeft.x, -leftToRight.x)
    }

    func testTheShiftStaysBetween8And22PercentOfTheWidth() {
        let small = CameraFramingShift.shift(layout: .wideDock, panelOpen: true, viewWidth: 2000, panelWidth: 100, rightToLeft: false)
        XCTAssertEqual(small.x, -0.08, accuracy: 1e-9)
        let large = CameraFramingShift.shift(layout: .phoneLandscapeRail, panelOpen: true, viewWidth: 700, panelWidth: 600, rightToLeft: false)
        XCTAssertEqual(large.x, -0.48 * 0.45, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(large.x, -0.22)
        let zeroWidth = CameraFramingShift.shift(layout: .wideDock, panelOpen: true, viewWidth: 0, panelWidth: 380, rightToLeft: false)
        XCTAssertEqual(zeroWidth.x, -0.48 * 0.45, accuracy: 1e-9)
    }

    func testABottomPanelMovesTheSubjectUp() {
        let shift = CameraFramingShift.shift(layout: .narrowBottomSheet, panelOpen: true, viewWidth: 620, panelWidth: 620, rightToLeft: false)
        XCTAssertEqual(shift.x, 0)
        XCTAssertEqual(shift.y, 0.14, accuracy: 1e-9)
    }
}
