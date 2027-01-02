import XCTest
@testable import GamePresentation

/// Decision 2572: in small windows (an iPhone SE on its side, a third of an
/// iPad) nothing lies over the map's credit, and the 3D map's top row stays on
/// the screen. As the Android app's `LandscapeHudPolishTest` and
/// `CoachCardLayoutTest`.
final class NarrowHUDClearanceTests: XCTestCase {
    /// How wide `text` is at `size`, a little over what the system font takes:
    /// a full-width sign an em, the rest 0.58 of one.
    private func width(_ text: String, _ size: Double) -> Double {
        text.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 1 : 0.58) * size }
    }

    /// Its height on lines at most `room` wide.
    private func height(_ text: String, _ size: Double, room: Double) -> Double {
        (width(text, size) / room).rounded(.up) * size * 1.2 + 2
    }

    private let credits = DisplayLanguage.allCases.flatMap { language in
        [true, false].map { DataSourceCredits.mapCorner(baseMap: $0, railways: true, at: nil, in: language) }
            + ["© OpenMapTiles © OpenStreetMap · \(DataSourceCredits.officialSources(of: .hongKong, in: language))",
               "© OpenMapTiles © OpenStreetMap · \(DataSourceCredits.officialSources(of: .kansai, in: language))",
               "© OpenMapTiles © OpenStreetMap · \(DataSourceCredits.officialSources(of: .rovaniemi, in: language))"]
    }

    /// caption2 from the usual size to xxxLarge, in every small window.
    func testTheCreditStaysInItsBand() {
        for text in credits {
            for window in [320.0, 375, 568, 667] {
                let room = window - 68
                for preferred in [11.0, 13, 15, 17] {
                    let size = MapCreditLayout.fontSize(preferred: preferred) { height(text, $0, room: room) }
                    XCTAssertLessThanOrEqual(size, preferred)
                    XCTAssertGreaterThanOrEqual(size, MapCreditLayout.smallestFont)
                    XCTAssertLessThanOrEqual(height(text, size, room: room), MapCreditLayout.band, "\(text) in \(window) at \(preferred)")
                }
            }
        }
    }

    func testTheCreditKeepsThePlayersSizeWhereItFits() {
        XCTAssertEqual(MapCreditLayout.fontSize(preferred: 17) { _ in 30 }, 17)
        XCTAssertEqual(MapCreditLayout.fontSize(preferred: 17) { $0 * 2.4 }, 12.5)
        XCTAssertEqual(MapCreditLayout.fontSize(preferred: 17) { _ in 99 }, 9, "never smaller; never cut either")
        XCTAssertEqual(MapCreditLayout.fontSize(preferred: 8) { _ in 99 }, 8)
    }

    /// Apple's logo at one end and its legal link at the other, moved in by
    /// a phone's tools column.
    func testTheCreditStaysBetweenApplesMarks() {
        for window in [320.0, 375, 568, 667] {
            for column in [0.0, 76] where column == 0 || window > 400 {
                let leading = 10.0, trailing = 10 + column
                let logo = (leading - 4)...(leading + 76), legal = (window - trailing - 96)...(window - trailing + 4)
                let lane = MapCreditLayout.lane(width: window, leading: leading, trailing: trailing, marks: [legal, logo])
                XCTAssertGreaterThanOrEqual(lane.lowerBound, logo.upperBound + MapCreditLayout.gap)
                XCTAssertLessThanOrEqual(lane.upperBound, legal.lowerBound - MapCreditLayout.gap)
                XCTAssertGreaterThan(lane.upperBound - lane.lowerBound, 100, "\(window) \(column)")
            }
        }
        // Before: 45 % of the whole view, in its middle, over the legal link.
        XCTAssertGreaterThan(568 * (0.5 + 0.225), 568 - 86 - 96.0)
        XCTAssertEqual(MapCreditLayout.lane(width: 400, leading: 10, trailing: 10, marks: []), 10...390)
        XCTAssertEqual(MapCreditLayout.lane(width: 50, leading: 40, trailing: 40, marks: []), 40...40, "no room: no crash")
    }

    /// The tutorial's card in every corner of a small real-world map.
    func testTheTutorialsCardStandsOverTheCredit() {
        typealias Frame = TutorialCardPlacement.Frame
        for (w, h) in [(320.0, 568.0), (375, 667), (568, 320), (667, 375), (320, 1024)] {
            let bounds = Frame(x: 0, y: 0, width: w, height: h)
            let targets: [Frame?] = [nil, Frame(x: 10, y: h - 90, width: 48, height: 48), Frame(x: 10, y: 10, width: 48, height: 48),
                                     Frame(x: w - 58, y: h / 2, width: 48, height: 48)]
            for target in targets {
                for card in [150.0, 200] {
                    let placement = TutorialCardPlacement(target: target, controls: target.map { [$0] } ?? [], required: [], map: nil, maxWidth: 300)
                        .over(creditsBand: MapCreditLayout.band)
                    let frame = placement.frame(in: bounds) { .init(width: min(300, $0.width), height: min(card, $0.height)) }
                    XCTAssertLessThanOrEqual(frame.maxY, h - MapCreditLayout.band, "\(w) × \(h), \(String(describing: target))")
                    XCTAssertGreaterThanOrEqual(frame.minY, 0)
                }
            }
        }
    }

    /// The 3D map's cash, messages and menu between the map's buttons and the
    /// clock, or under them.
    func testTheCompanyBarFitsOrHasItsOwnRow() {
        let landscape = MapStageHUD(mode: .landscapePhone)
        for width in [568.0, 667, 734, 812] {
            for scale in [1.0, 1.2, 1.4] {
                let bar = 300 * scale, corner = MapStageHUD.clockCornerWidth * scale
                if landscape.companyBarHasOwnRow(safeWidth: width, bar: bar, corner: corner) {
                    XCTAssertLessThanOrEqual(bar + 2 * HUDMargins.edge, width, "alone it fits")
                } else {
                    XCTAssertLessThanOrEqual(20 + 80 + 8 + bar + 8 + corner, width)
                }
            }
        }
        // Measured on an iPhone SE on its side, with a billion in cash.
        XCTAssertFalse(landscape.companyBarHasOwnRow(safeWidth: 667, bar: 390, corner: 150), "the usual text, the clock on two lines")
        XCTAssertTrue(landscape.companyBarHasOwnRow(safeWidth: 667, bar: 452, corner: 219), "the largest text")
        XCTAssertFalse(landscape.companyBarHasOwnRow(safeWidth: 812, bar: 390, corner: 150), "room for both")
        XCTAssertFalse(landscape.companyBarHasOwnRow(safeWidth: 568, bar: 0, corner: 150), "not measured yet")
        XCTAssertTrue(MapStageHUD(mode: .portraitPhone).companyBarHasOwnRow(safeWidth: 375, bar: 0, corner: 0))
    }
}
