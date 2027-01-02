import Foundation
import GamePresentation
import XCTest

/// Decision 2575: on an iPhone SE on its side with the largest standard text
/// the 2D map's corner (the saved views' button, the place's name, the
/// overview map), its row of zoom buttons and the map's ⓘ button stood on
/// each other. Measured on the Simulator: 667 × 375 points, no safe area,
/// the credits' band 30.
final class MapCornerStackTests: XCTestCase {
    private let mapHeight = 375.0
    private let screenBottom = 30.0
    private let trailing = 590.0
    private let rowWidth = 188.0
    private let rowEnd = 600.0
    /// The ⓘ button, taller than the band, and the credit beside it.
    private let info = ScreenFrame(x: 552, y: 331, width: 42, height: 41)
    private let credit = ScreenFrame(x: 6, y: 341, width: 393, height: 32)
    private let statusBar = ScreenFrame(x: 0, y: 0, width: 595, height: 103)
    private let layers = ScreenFrame(x: 10, y: 113, width: 329, height: 52)
    private let place = ScreenSize(width: 180, height: 34)
    private let map = ScreenSize(width: 120, height: 118)

    private func overlaps(_ a: ScreenFrame, _ b: ScreenFrame) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    /// The row as it stands above the band.
    private func row(_ credits: [ScreenFrame], height: Double = 375) -> ScreenFrame {
        let foot = MapCornerRow.footAboveBand(rowEnd: rowEnd, rowWidth: rowWidth, screenBottom: screenBottom,
                                              mapHeight: height, credits: credits)
        return ScreenFrame(x: rowEnd - rowWidth, y: height - foot - MapCornerRow.height, width: rowWidth, height: MapCornerRow.height)
    }

    /// The stack's foot, as `MapView` asks for it.
    private func stackFoot(row: ScreenFrame, credits: [ScreenFrame], start: Double) -> Double {
        mapHeight - HUDMargins.edge - HUDMargins.legendFootUnderPanel(
            standard: screenBottom, screenBottom: screenBottom, mapHeight: mapHeight,
            legendStart: start, legendEnd: trailing, beside: [], above: [row] + credits
        )
    }

    /// What shows, from the foot up.
    private func frames(_ stack: MapCornerStack, place: ScreenSize, foot: Double) -> [ScreenFrame] {
        var bottom = foot
        return [stack.showsMiniMap ? map : nil, stack.showsPlace ? place : nil, MapCornerStack.button].compactMap { $0 }.map { size in
            defer { bottom -= size.height + HUDMargins.cornerStackGap }
            return ScreenFrame(x: trailing - size.width, y: bottom - size.height, width: size.width, height: size.height)
        }
    }

    func testTheRowStandsClearOfTheInfoButton() {
        XCTAssertNil(MapCornerRow.bandEnd(rowWidth: rowWidth, viewportWidth: 667, trailingInset: 67, credits: [info, credit]),
                     "no room in the band with the largest text")
        let row = row([info, credit])
        XCTAssertFalse(overlaps(row, info))
        XCTAssertLessThanOrEqual(row.y + row.height + MapCornerRow.creditGap, info.y)
        // Where it stood before: on the button.
        XCTAssertTrue(overlaps(ScreenFrame(x: row.x, y: mapHeight - screenBottom - 2 - 28, width: rowWidth, height: 28), info))
    }

    func testTheRowStaysJustAboveTheBandWithoutATallCredit() {
        let foot = screenBottom + MapCornerRow.bandGap
        func stands(_ credits: [ScreenFrame]) -> Double {
            MapCornerRow.footAboveBand(rowEnd: rowEnd, rowWidth: rowWidth, screenBottom: screenBottom, mapHeight: mapHeight, credits: credits)
        }
        XCTAssertEqual(stands([]), foot)
        XCTAssertEqual(stands([credit]), foot, "beside the row, not under it")
        XCTAssertEqual(stands([ScreenFrame(x: 560, y: 350, width: 30, height: 20)]), foot, "inside the band")
        XCTAssertEqual(stands([ScreenFrame(x: 560, y: 0, width: 0, height: 0)]), foot, "not laid out yet")
    }

    func testAPanelEndsAboveALiftedRow() {
        XCTAssertEqual(MapCornerRow.panelRaise(underPanel: true, inBand: false, lift: 16), 52)
        XCTAssertEqual(MapCornerRow.panelRaise(underPanel: true, inBand: true, lift: 16), 0)
        XCTAssertEqual(MapCornerRow.panelRaise(underPanel: false, inBand: false, lift: 16), 0)
    }

    /// Everything in the corner at once, at every height of the status bar
    /// and every size of the name: nothing stands on anything else.
    func testNothingInTheCornerStandsOnAnythingElse() {
        let row = row([info, credit])
        for statusDepth in stride(from: 50.0, through: 130, by: 5) {
            for placeHeight in [24.0, 34, 44] {
                let bar = ScreenFrame(x: 0, y: 0, width: 595, height: statusDepth)
                let foot = stackFoot(row: row, credits: [info, credit], start: 470)
                let name = ScreenSize(width: 180, height: placeHeight)
                let stack = MapCornerStack.fitting(foot: foot, trailing: trailing, button: MapCornerStack.button, place: name,
                                                   miniMap: map, above: [bar, layers])
                let shown = frames(stack, place: name, foot: foot)
                for (index, frame) in shown.enumerated() {
                    for other in [row, info, bar, layers] + shown.dropFirst(index + 1) {
                        XCTAssertFalse(overlaps(frame, other), "\(frame) on \(other), status bar \(statusDepth)")
                    }
                }
            }
        }
    }

    func testTheNameGoesFirstThenTheMapAndTheButtonStays() {
        func fitting(_ foot: Double, name: ScreenSize? = nil) -> MapCornerStack {
            MapCornerStack.fitting(foot: foot, trailing: trailing, button: MapCornerStack.button, place: name ?? place,
                                   miniMap: map, above: [statusBar, layers])
        }
        XCTAssertEqual(fitting(400), MapCornerStack(showsPlace: true, showsMiniMap: true))
        XCTAssertEqual(fitting(286), MapCornerStack(showsPlace: false, showsMiniMap: true))
        XCTAssertEqual(fitting(250), MapCornerStack(showsPlace: true, showsMiniMap: false))
        XCTAssertEqual(fitting(160), MapCornerStack(showsPlace: false, showsMiniMap: false))
        // The layer strip counts only where it reaches over the corner.
        XCTAssertEqual(MapCornerStack.fitting(
            foot: 286, trailing: trailing, button: MapCornerStack.button, place: nil, miniMap: map,
            above: [statusBar, ScreenFrame(x: 10, y: 113, width: 560, height: 52)]
        ).showsMiniMap, false)
        // Nothing measured yet: all of it.
        XCTAssertEqual(MapCornerStack.fitting(
            foot: 286, trailing: trailing, button: MapCornerStack.button, place: place, miniMap: map,
            above: [ScreenFrame(x: 0, y: 0, width: 0, height: 0)]
        ), MapCornerStack(showsPlace: true, showsMiniMap: true))
    }

    /// The map keeps to these rules: the row and the credits are held clear
    /// even past the usual foot, the stack asks what fits, and the panel
    /// ends above the lifted row.
    func testTheMapUsesTheRules() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let map = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/MapView.swift"), encoding: .utf8)
        let screen = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/ContentView.swift"), encoding: .utf8)
        XCTAssertTrue(map.contains("above: ([screen.stationMasterFrame.offsetBy(dx: -global.minX, dy: -global.minY), cornerRowFrame]"))
        XCTAssertTrue(map.contains("MapCornerRow.footAboveBand("))
        XCTAssertTrue(map.contains("MapCornerStack.fitting("))
        XCTAssertTrue(map.contains("stack.showsPlace, let currentPlace"))
        XCTAssertTrue(map.contains("if stack.showsMiniMap, miniMap?.isShown"))
        XCTAssertTrue(screen.contains("lift: Double(screen.mapRowLift)"))
    }
}
