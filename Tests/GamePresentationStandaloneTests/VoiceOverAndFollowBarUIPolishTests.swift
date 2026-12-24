import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1944: what VoiceOver reads in the cab, at the handle and on the
/// 3D map; the train's follow bar in a narrow upright window; the 44-point
/// touches of the flight card and the inspector; and the ends of the new
/// line card's steppers. The app's target does not build on Linux, so its
/// views are read as text.
final class VoiceOverAndFollowBarUIPolishTests: XCTestCase {
    private typealias View = Map3DFollow.View
    private static let languages: [DisplayLanguage] = [.english, .traditionalChinese, .japanese]

    private func source(_ file: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/\(file)"), encoding: .utf8)
    }

    /// The text from `opening` to the first `closing` after it.
    private func block(_ opening: String, to closing: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let end = try XCTUnwrap(text.range(of: closing, range: start.upperBound..<text.endIndex), closing)
        return String(text[start.lowerBound..<end.upperBound])
    }

    // MARK: - The cab's way out

    func testTheCabButtonSaysItLeavesTheCabOnlyFromInside() {
        for language in Self.languages {
            let out = View.cab.followBarHint(selection: .cab, in: language)
            XCTAssertNotEqual(out, View.cab.hint(in: language))
            for selection in View.allCases where selection != .cab {
                XCTAssertEqual(View.cab.followBarHint(selection: selection, in: language), View.cab.hint(in: language), "\(selection)")
            }
            for option in View.allCases where option != .cab {
                XCTAssertEqual(option.followBarHint(selection: .cab, in: language), option.hint(in: language), "\(option)")
            }
        }
        XCTAssertEqual(View.cab.followBarHint(selection: .cab, in: .english), "Tap again to leave the cab and go back to the view before.")
        XCTAssertEqual(View.cab.followBarHint(selection: .cab, in: .traditionalChinese), "再點一次離開駕駛室，回到原本的視角。")
        XCTAssertEqual(View.cab.followBarHint(selection: .cab, in: .japanese), "もう一度タップすると運転台を出て、元の視点に戻ります。")
    }

    /// A boat's bridge tapped again stays where it is: only a train's bar
    /// is bound to go back out.
    func testOnlyATrainsBarSaysSo() throws {
        let bars = try source("Map3D/Map3DFollowBars.swift")
        XCTAssertEqual(bars.components(separatedBy: "leavesCab: true").count - 1, 1)
        XCTAssertTrue(try block("struct Map3DFollowBar: View {", to: "\n}\n", in: bars).contains("leavesCab: true"))
        XCTAssertTrue(bars.contains("leavesCab ? option.followBarHint(selection: selection, in: language)"))
    }

    // MARK: - The driving panel's speed

    private func reading(speed: Int, limit: Int?, isOverspeed: Bool) -> ManualDrive.Reading {
        ManualDrive.Reading(
            phase: .driving, notch: .neutral, speed: speed, limit: limit, isOverspeed: isOverspeed, remainingTenths: nil, lateness: 0,
            stopAhead: false, isAssisting: false, isTooFastForAssist: false, predictedTenths: nil, slip: nil, protection: nil, result: nil
        )
    }

    func testTheSpeedIsReadWithItsLimitAndGoingOverIt() {
        let over = reading(speed: 82, limit: 75, isOverspeed: true)
        XCTAssertEqual(over.speedValue(in: .english), "82 km/h, limit 75 km/h, over the limit")
        XCTAssertEqual(over.speedValue(in: .traditionalChinese), "82 km/h，限速 75 km/h，已超速")
        XCTAssertEqual(over.speedValue(in: .japanese), "82 km/h、制限75 km/h、速度超過")
        XCTAssertEqual(reading(speed: 60, limit: 75, isOverspeed: false).speedValue(in: .english), "60 km/h, limit 75 km/h")
        XCTAssertEqual(reading(speed: 60, limit: nil, isOverspeed: false).speedValue(in: .traditionalChinese), "60 km/h")
        XCTAssertEqual(ManualDrive.Reading.speedTitle(in: .traditionalChinese), "時速")
    }

    func testTheSpeedFigureIsReadByThatRule() throws {
        let speed = try block("private func speed(_ reading:", to: "\n    }\n", in: source("Map3D/Map3DDriveControls.swift"))
        XCTAssertTrue(speed.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(speed.contains("reading.speedValue(in: language)"))
        XCTAssertTrue(speed.contains("\"map3D.drive.speed\""))
    }

    // MARK: - The 3D map's name

    func testTheMapIsNamedWithThePlaceUnderTheCamera() {
        let place = CurrentPlaceName(primary: "左營", kind: .station)
        XCTAssertEqual(Map3DFollow.mapLabel(place: nil, in: .traditionalChinese), "3D 地圖")
        XCTAssertEqual(Map3DFollow.mapLabel(place: place, in: .traditionalChinese), "3D 地圖，目前位置：左營")
        for language in Self.languages {
            XCTAssertTrue(Map3DFollow.mapLabel(place: place, in: language).hasPrefix(Map3DFollow.mapLabel(place: nil, in: language)))
            XCTAssertTrue(Map3DFollow.mapLabel(place: place, in: language).contains("左營"))
        }
    }

    /// Read in a modifier of its own: a new place must not make the whole
    /// 3D screen again (decision 1074).
    func testThePlaceIsReadApartFromTheScreen() throws {
        let screen = try source("Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains("""
                        .modifier(Map3DViewVoiceOver(currentPlace: currentPlace, language: language))
                        .accessibilityIdentifier("map3D.view")
        """))
        let modifier = try block("private struct Map3DViewVoiceOver: ViewModifier {", to: "\n}\n", in: screen)
        XCTAssertTrue(modifier.contains(".accessibilityLabel(Text(verbatim: Map3DFollow.mapLabel(place: currentPlace.place"))
    }

    // MARK: - The follow bar in a narrow upright window

    func testTheButtonsTakeTheirOwnRowOnlyInANarrowUprightWindow() {
        func own(_ width: Double, compactWidth: Bool = true, compactHeight: Bool = false) -> Bool {
            Map3DFollowBarLayout.buttonsTakeOwnRow(compactWidth: compactWidth, compactHeight: compactHeight, barWidth: width)
        }
        for width in [296.0, 351, 366, 416, Map3DFollowBarLayout.leastSharedWidth - 1] {
            XCTAssertTrue(own(width), "\(width)")
            XCTAssertFalse(own(width, compactHeight: true), "a phone on its side keeps its two rows")
            XCTAssertFalse(own(width, compactWidth: false))
        }
        XCTAssertFalse(own(Map3DFollowBarLayout.leastSharedWidth))
        XCTAssertFalse(own(0), "not measured yet")
    }

    /// 375 points less the screen's margins: beside every button the name
    /// had nothing left; the buttons' own row holds them all, down to the
    /// narrowest window (320).
    func testTheRowsHoldTheirPartsAtTheNarrowestWidths() {
        typealias Layout = Map3DFollowBarLayout
        let buttons = Layout.driveButton + 5 * Layout.button
        XCTAssertLessThan(351 - Layout.margins - buttons - 8 * Layout.spacing, 0)
        for bar in [296.0, 351] {
            let inner = bar - Layout.margins
            XCTAssertGreaterThanOrEqual(inner - Layout.button - 3 * Layout.spacing, Layout.leastTitle, "the name beside the stop, \(bar)")
        }
        XCTAssertGreaterThanOrEqual(351 - Layout.margins, buttons - Layout.button + 4 * Layout.spacing, "the buttons in one row")
    }

    func testNoButtonOfTheTrainsBarIsLost() throws {
        let bar = try block("struct Map3DFollowBar: View {", to: "\n}\n", in: source("Map3D/Map3DFollowBars.swift"))
        for id in ["map3D.drive.start", "map3D.follow.cabInterior", "map3D.follow.cabAnnouncer", "map3D.follow.horn", "map3D.follow.stop"] {
            XCTAssertEqual(bar.components(separatedBy: ".accessibilityIdentifier(\"\(id)\")").count - 1, 1, id)
        }
        let narrow = try block("private var narrow: some View {", to: "\n    }\n", in: bar)
        for part in ["speed", "title", "stop", "ChipFlow(spacing: Self.spacing) { actions }", "ChipFlow(spacing: Self.spacing) { choices }"] {
            XCTAssertTrue(narrow.contains(part), part)
        }
    }

    // MARK: - 44-point touches

    func testTheFlightCardsButtonsTakeA44PointTouch() throws {
        let bars = try source("Map3D/Map3DFollowBars.swift")
        let cards = try block("private enum Map3DFlightCardClose {", to: "\"map3D.spotterTV.waiting\"", in: bars)
        XCTAssertTrue(cards.contains("TouchTargetButtonStyle(size: CGSize(width: 32, height: 32), reach: 6)"))
        XCTAssertEqual(cards.components(separatedBy: ".buttonStyle(Map3DFlightCardClose.style)").count - 1, 2)
        XCTAssertEqual(cards.components(separatedBy: ".frame(maxWidth: .infinity, minHeight: 44)").count - 1, 2)
        for short in ["minHeight: 34)", "minHeight: 36)"] { XCTAssertFalse(cards.contains(short), short) }
    }

    /// Drawn 38 high and touched 3 past it, in rows 6 or 8 apart: 44 each,
    /// none shared.
    func testTheInspectorsButtonsTakeA44PointTouch() throws {
        let inspector = try source("InspectorView.swift")
        XCTAssertFalse(inspector.contains(".buttonStyle(ThemeSelectableButtonStyle("))
        XCTAssertFalse(inspector.contains(".frame(height: 30)"), "a fixed height cuts large words off")
        let style = try block("private struct InspectorButtonStyle: ButtonStyle {", to: "\n}\n", in: inspector)
        XCTAssertTrue(style.contains(".touchTarget(around: CGSize(width: 44, height: 38), reach: 3)"))
        XCTAssertTrue(style.contains("reduceMotion ? 0.97"), "with Reduce Motion it only dims")
        XCTAssertTrue(inspector.contains("private static let chipRow: CGFloat = 38"))
        XCTAssertTrue(inspector.contains("TouchTargetButtonStyle(size: CGSize(width: 44, height: chipRow), reach: 3)"))
        XCTAssertEqual(inspector.components(separatedBy: ".frame(minHeight: Self.chipRow)").count - 1, 2)
        let lines = try block("private func lineButtons(", to: "\n    }\n", in: inspector)
        XCTAssertTrue(lines.contains(".padding(.vertical, 3)\n        }\n        .padding(.vertical, -3)"), "a scroll view takes no touch outside itself")
    }

    // MARK: - The new line's card

    private func preview(limited: Bool, buying: Int, trains: [Int]) -> LineConfirmationPreview {
        LineConfirmationPreview(
            figures: "", direction: "", firstTrain: "", lastTrain: "",
            rows: zip(LineConfirmation.Period.allCases, trains).map { .init(period: $0, hours: "", trains: $1, headway: 10) },
            trainsToBuy: buying, cost: .zero, shortfall: nil, trackLimit: limited ? "limit" : nil
        )
    }

    func testTheTrainStepperEndsAtOneAndAtTheMost() {
        let most = LineConfirmation.maximumTrains
        let free = preview(limited: false, buying: most, trains: [1, 2, most])
        XCTAssertEqual(free.rows.map(free.canRemoveTrain(from:)), [false, true, true])
        XCTAssertEqual(free.rows.map(free.canAddTrain(to:)), [true, true, false])
    }

    /// Once the card says the track holds two, asking for a third changes
    /// nothing; a quieter time of day can still have its second.
    func testTheTrainStepperEndsAtWhatTheTrackHolds() {
        let held = preview(limited: true, buying: 2, trains: [2, 1])
        XCTAssertEqual(held.rows.map(held.canAddTrain(to:)), [false, true])
        XCTAssertEqual(held.rows.map(held.canRemoveTrain(from:)), [true, false])
    }

    func testTheHoursStepperEndsWhereTheHoursDo() {
        let step = LineConfirmation.minuteStep
        let usual = LineConfirmation(name: "")
        for minutes in [step, -step] {
            XCTAssertTrue(usual.canMoveOpen(by: minutes))
            XCTAssertTrue(usual.canMoveClose(by: minutes))
        }
        let widest = LineConfirmation(name: "", open: 0, close: ServiceWindow.latestClose)
        XCTAssertFalse(widest.canMoveOpen(by: -step))
        XCTAssertFalse(widest.canMoveClose(by: step))
        let shortest = LineConfirmation(name: "", open: 600, close: 600 + LineConfirmation.shortestDay)
        XCTAssertFalse(shortest.canMoveOpen(by: step))
        XCTAssertFalse(shortest.canMoveClose(by: -step))
    }

    func testTheCardUsesTheRulesStacksAtLargeSizesAndIsFeltOnce() throws {
        let card = try source("LineConfirmationCard.swift")
        for rule in ["canMove(step) ? {", "canMove(-step) ? {", "preview.canAddTrain(to: row) ? {", "preview.canRemoveTrain(from: row) ? {"] {
            XCTAssertTrue(card.contains(rule), rule)
        }
        XCTAssertTrue(try block("private func titleAndFigure(", to: "\n    }\n", in: card).contains("if dynamicTypeSize.isAccessibilitySize {"))
        XCTAssertEqual(card.components(separatedBy: "titleAndFigure {").count - 1, 2)
        XCTAssertEqual(card.components(separatedBy: ".sensoryFeedback(").count - 1, 1)
        // Only when the line did open.
        XCTAssertTrue(card.contains("if session.lineConfirmation == nil {\n                    linesOpened += 1"))
    }
}
