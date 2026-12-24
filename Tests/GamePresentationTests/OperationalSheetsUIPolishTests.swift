import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1942: the purchase, lesson, fleet, map-picker and stamp sheets
/// on a phone on its side, at the largest text sizes and with Reduce
/// Motion. The rules are tested as they are; the app's target does not
/// build on Linux, so what only a view holds is read as text.
@MainActor
final class OperationalSheetsUIPolishTests: XCTestCase {
    private nonisolated static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    /// The declaration opened by `opening` within `text`, to the closing
    /// brace at its own indentation.
    private func block(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let line = text[..<start.lowerBound].components(separatedBy: "\n").last ?? ""
        let indent = String(line.prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    // MARK: - The map picker

    func testTheMapTakesHalfAnUprightWindowUntilASearchOpens() {
        XCTAssertEqual(RealWorldPickerLayout.portraitPreviewHeight(containerHeight: 650, isSearching: false), 325)
        XCTAssertEqual(RealWorldPickerLayout.portraitPreviewHeight(containerHeight: 650, isSearching: true), 169)
        XCTAssertEqual(RealWorldPickerLayout.portraitPreviewHeight(containerHeight: 651, isSearching: false), 326, "whole points")
    }

    func testTheSearchingMapStaysBetweenItsLeastAndMostHeights() {
        // What the keyboard leaves of a phone, and a tall iPad.
        XCTAssertEqual(RealWorldPickerLayout.portraitPreviewHeight(containerHeight: 350, isSearching: true), 120)
        XCTAssertEqual(RealWorldPickerLayout.portraitPreviewHeight(containerHeight: 1_200, isSearching: true), 200)
    }

    func testTheSearchingMapIsNeverTallerThanTheBrowsingOneAndLeavesTheListHalf() {
        for height in stride(from: 0.0, through: 1_400, by: 7) {
            let browsing = RealWorldPickerLayout.portraitPreviewHeight(containerHeight: height, isSearching: false)
            let searching = RealWorldPickerLayout.portraitPreviewHeight(containerHeight: height, isSearching: true)
            XCTAssertLessThanOrEqual(searching, browsing, "\(height)")
            XCTAssertGreaterThanOrEqual(height - searching, (height / 2).rounded(.down), "\(height)")
            if height >= 240 { XCTAssertGreaterThanOrEqual(searching, 120, "\(height)") }
        }
    }

    func testAWindowNotYetMeasuredHasNoMap() {
        for height in [0, -40, .nan, .infinity, -.infinity] as [Double] {
            for searching in [false, true] {
                XCTAssertEqual(RealWorldPickerLayout.portraitPreviewHeight(containerHeight: height, isSearching: searching), 0)
            }
        }
    }

    /// The keyboard leaves an upright phone wider than it is tall: read off
    /// that, the picker turned to its sideways layout mid-search.
    func testTheKeyboardDoesNotTurnThePickerSideways() throws {
        XCTAssertFalse(RealWorldPickerLayout.isSideBySide(width: 393, height: 650))
        XCTAssertTrue(RealWorldPickerLayout.isSideBySide(width: 750, height: 330))
        let picker = try source("RealWorldPicker.swift")
        XCTAssertFalse(picker.contains("if size.width > size.height"))
        XCTAssertTrue(picker.contains("} action: { isSideBySide = $0 }\n                    .ignoresSafeArea(.keyboard)"))
    }

    func testThePickerFollowsTheSearchAndReduceMotion() throws {
        let picker = try source("RealWorldPicker.swift")
        XCTAssertTrue(picker.contains("containerHeight: Double(size.height), isSearching: isSearchOpen"))
        XCTAssertTrue(picker.contains(".animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: isSearchOpen)"))
        let leaver = try block("private struct SearchLeaver: View {", in: picker)
        XCTAssertTrue(leaver.contains(#"@Environment(\.isSearching)"#), "read inside the search's view")
        XCTAssertTrue(leaver.contains("dismissSearch()"))
    }

    func testTheLocationNoteClosesByATouchOfFortyFourPoints() throws {
        let note = try block("private func locationNote(", in: source("RealWorldPicker.swift"))
        XCTAssertTrue(note.contains("TouchTargetButtonStyle(size: CGSize(width: 28, height: 28), reach: 8)"), "28 + 8 + 8 = 44")
        // The 8 points past the button on its outer sides are the note's own.
        XCTAssertTrue(note.contains(".padding(.horizontal, 12)"))
        XCTAssertTrue(note.contains(".padding(.vertical, 8)"))
    }

    // MARK: - The cards that end a purchase and a lesson

    func testTheResultCardsAlwaysScroll() throws {
        for (file, type) in [("RealLineAcquisitionCards.swift", "struct AcquisitionCompleteCard: View {"), ("GoalsPanel.swift", "struct LessonResultCard: View {")] {
            let body = try block("var body: some View {", in: block(type, in: source(file)))
            XCTAssertTrue(body.contains("ScrollView {\n            card.frame(maxWidth: .infinity)"), type)
            XCTAssertTrue(body.contains(".scrollBounceBehavior(.basedOnSize)"), type)
            XCTAssertTrue(body.contains(".defaultScrollAnchor(.center, for: .alignment)"), "\(type) stands in the middle where it fits")
            XCTAssertTrue(body.contains(".sensoryFeedback("), type)
            XCTAssertFalse(body.contains("if back == nil"), type)
        }
        let acquisition = try source("RealLineAcquisitionCards.swift")
        let complete = try block("struct AcquisitionCompleteCard: View {", in: acquisition)
        XCTAssertTrue(try block("private var card: some View {", in: complete).contains("\"acquired.done\""), "OK scrolls with the card")
    }

    /// `GameAudio` taps the phone as the line is bought; the seal's own tap
    /// waits until it has landed.
    func testTheSealTapsThePhoneOnceItHasLanded() throws {
        let complete = try block("struct AcquisitionCompleteCard: View {", in: source("RealLineAcquisitionCards.swift"))
        XCTAssertTrue(complete.contains(".sensoryFeedback(.success, trigger: landed)"))
        XCTAssertTrue(complete.contains("} completion: {\n                landed = true"))
        XCTAssertTrue(complete.contains("guard !reduceMotion else { return }"))
    }

    // MARK: - The purchase card

    func testAPurchaseThatNeedsALoanHasOneMainAction() throws {
        let offer = try block("struct RealLineOfferCard: View {", in: source("RealLineAcquisitionCards.swift"))
        XCTAssertEqual(offer.components(separatedBy: "ThemeProminentButtonStyle()").count - 1, 2)
        let borrow = try XCTUnwrap(offer.range(of: "\"acquire.borrowAndBuy\")"))
        let buy = try XCTUnwrap(offer.range(of: "\"acquire.buy\")"))
        XCTAssertTrue(offer[borrow.upperBound..<buy.lowerBound].contains("} else {"), "one or the other")
    }

    // MARK: - The fleet

    private func pingxi() throws -> (GameSession, LineID) {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI", rules: .simple)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" })
        let offer = session.realLineBundleOffer(for: session.realLineBundle(of: line))
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        return (session, try XCTUnwrap(session.world.lines.first?.id))
    }

    func testARowOfATrainOnTheTrackGoesToTheMap() throws {
        let (session, _) = try pingxi()
        let train = try XCTUnwrap(session.world.trains.first { $0.position != nil })
        for onMap3D in [false, true] {
            XCTAssertEqual(session.fleetRowTap(on: train.id, onMap3D: onMap3D), .showOnMap)
        }
    }

    func testARowOfATrainWithNoLineOffersItsLinesOverTheThreeDMap() throws {
        let (session, line) = try pingxi()
        session.purchaseTrain(of: nil, cars: 1)
        let id = try XCTUnwrap(session.selectedTrain?.id)
        XCTAssertNil(session.world.train(id: id)?.position)
        XCTAssertEqual(session.fleetRowTap(on: id, onMap3D: true), .chooseLine)
        XCTAssertFalse(session.assignToLineChoices(for: id).isEmpty, "never an empty choice")
        XCTAssertEqual(session.fleetRowTap(on: id, onMap3D: false), .showOnMap, "the 2D map's details card says how it is")
        session.assignUnplacedTrain(id, to: line)
        XCTAssertEqual(session.fleetRowTap(on: id, onMap3D: true), .showOnMap, session.message?.text ?? "")
    }

    func testARowOfATrainOffTheTrackOpensItsLineOverTheThreeDMap() throws {
        let (session, line) = try pingxi()
        session.purchaseTrain(of: nil, cars: 1)
        let id = try XCTUnwrap(session.selectedTrain?.id)
        var world = session.world
        try world.assignTrain(id, to: line)
        session.world = world
        XCTAssertNil(session.world.train(id: id)?.position)
        XCTAssertEqual(session.fleetRowTap(on: id, onMap3D: true), .openLine(line))
    }

    func testARowOfATrainNoLineCanTakeOpensTheLines() throws {
        let session = GameSession(world: GameWorld.newGame(balance: Money(100_000_000_000)), language: .traditionalChinese)
        session.purchaseTrain(of: .e500ChuKuang, cars: 4)
        let id = try XCTUnwrap(session.selectedTrain?.id)
        XCTAssertEqual(session.fleetRowTap(on: id, onMap3D: true), .openLines)
        XCTAssertEqual(session.fleetRowTap(on: id, onMap3D: false), .showOnMap)
    }

    func testTheFleetFollowsTheRuleAndSaysHowItWent() throws {
        let fleet = try source("FleetOverviewSheet.swift")
        let open = try block("private func open(", in: fleet)
        XCTAssertTrue(open.contains("session.fleetRowTap(on: train.id, onMap3D: onMap3D)"))
        XCTAssertEqual(open.components(separatedBy: "dismiss()").count - 1, 1, "only the row that shows its train closes the list on the map")
        XCTAssertTrue(fleet.contains("StatusBanner(session: session, announces: false)"))
    }

    func testSellKeepsToItsOwnFortyFourPoints() throws {
        let fleet = try source("FleetOverviewSheet.swift")
        XCTAssertTrue(fleet.contains("sellStyle = TouchTargetButtonStyle(size: CGSize(width: 44, height: 44), reach: 0)"))
        let sell = try block("private func sellButton(", in: fleet)
        XCTAssertTrue(sell.contains(".frame(minWidth: 44, minHeight: 44)"))
        XCTAssertTrue(sell.contains(".buttonStyle(Self.sellStyle)"))
        XCTAssertTrue(try block("private func assignMenu(", in: fleet).contains(".frame(minWidth: 44, minHeight: 44)"))
        XCTAssertTrue(fleet.contains("HStack(spacing: Self.chipSpacing) {"))
    }

    func testTheFleetSummaryStacksAtTheLargestSizes() throws {
        let summary = try block("private var summaryCard: some View {", in: source("FleetOverviewSheet.swift"))
        XCTAssertTrue(summary.contains("dynamicTypeSize.isAccessibilitySize"))
        XCTAssertTrue(summary.contains("AnyLayout(VStackLayout("))
        XCTAssertTrue(summary.contains("ViewThatFits(in: .horizontal) {"))
    }

    // MARK: - The stamp passport

    func testThePassportFoldsByTheMotionRule() throws {
        let passport = try source("StationStampPassportView.swift")
        XCTAssertTrue(passport.contains(#"@Environment(\.accessibilityReduceMotion)"#))
        XCTAssertFalse(passport.contains("withAnimation(.ease"))
        XCTAssertEqual(passport.components(separatedBy: "withAnimation(").count - 1,
                       passport.components(separatedBy: "withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion))").count - 1)
    }
}
