import Foundation
import GamePresentation
import XCTest

/// Decision 2558 (P1-6): the touch areas, the lines of a button's words and
/// what stands in the top middle of the 3D map. The app's target does not
/// build on Linux, so how the views use them is read as text.
final class HUDAccessibilityLayoutTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    func testATouchAreaReachesFortyFourPoints() {
        for length in [0.0, 20, 30, 34, 43.5] {
            XCTAssertEqual(length + 2 * AccessibleLayout.touchOutset(length: length), 44, accuracy: 0.001)
        }
        XCTAssertEqual(AccessibleLayout.touchOutset(length: 44), 0)
        XCTAssertEqual(AccessibleLayout.touchOutset(length: 60), 0, "never less than what is drawn")
        XCTAssertEqual(AccessibleLayout.touchOutset(length: 30, reach: 4), 4, "not into a neighbour")
    }

    /// As Android's `actionLabelMaxLines`.
    func testLargerTextGetsASecondLine() {
        XCTAssertEqual(AccessibleLayout.actionLabelLines(isLargeText: false), 1)
        XCTAssertEqual(AccessibleLayout.actionLabelLines(isLargeText: true), 2)
    }

    /// The place ahead and the company bar never stand on each other.
    func testOneThingAtATimeInTheTopMiddle() {
        XCTAssertEqual(MapStageHUD.aheadLabelPlace(hasCompanyBar: false, middleIsTaken: false, showsMessage: false), .topEdge)
        XCTAssertEqual(MapStageHUD.aheadLabelPlace(hasCompanyBar: false, middleIsTaken: false, showsMessage: true), .topEdge)
        XCTAssertEqual(MapStageHUD.aheadLabelPlace(hasCompanyBar: true, middleIsTaken: false, showsMessage: false), .underCompanyBar)
        XCTAssertNil(MapStageHUD.aheadLabelPlace(hasCompanyBar: true, middleIsTaken: false, showsMessage: true), "the message stands there")
        for bar in [false, true] {
            for message in [false, true] {
                XCTAssertNil(MapStageHUD.aheadLabelPlace(hasCompanyBar: bar, middleIsTaken: true, showsMessage: message))
            }
        }
    }

    func testTheViewsUseThem() throws {
        let hud = try source("HUDView.swift")
        XCTAssertEqual(hud.components(separatedBy: ".buttonStyle(HUDCashButtonStyle())").count, 3, "the balance and the ∞")
        XCTAssertTrue(try source("AlongComponents.swift").contains("AccessibleLayout.actionLabelLines(isLargeText: dynamicTypeSize >= .xxLarge)"))
        XCTAssertTrue(try source("TutorialOverlay.swift").contains("tutorial.offersSkip("))
        let map = try source("Map3D/Map3DPreviewScreen.swift")
        XCTAssertEqual(map.components(separatedBy: "MapStageHUD.aheadLabelPlace(").count, 3, "at the edge, and under the bar")
        XCTAssertEqual(map.components(separatedBy: "                companyBar()\n").count, 1, "the bar only with its label")
    }

    /// The narrowest layout keeps the game menu beside the cash, in a row
    /// without the other buttons, so it is never the one cut off.
    func testTheNarrowestStatusBarKeepsTheMenuBesideTheCash() throws {
        let hud = try source("HUDView.swift")
        let start = try XCTUnwrap(hud.range(of: "cashRow(over: HUDTime(session: session, short: true))"))
        let end = try XCTUnwrap(hud.range(of: ".minimumScaleFactor(0.75)", range: start.upperBound..<hud.endIndex))
        let rows = hud[start.upperBound..<end.lowerBound].components(separatedBy: "HStack(spacing: 10) {")
        XCTAssertEqual(rows.count, 3)
        XCTAssertTrue(rows[1].contains("HUDCash(") && rows[1].contains("gameMenu"))
        XCTAssertFalse(rows[1].contains("speed") || rows[1].contains("HUDNewsBell("))
        for button in ["speed", "HUDRequestsButton(", "HUDSightsButton(", "HUDNewsBell("] {
            XCTAssertTrue(rows[2].contains(button), button)
        }
    }
}
