import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1946: one sheet at a time on the start screen and in the
/// settings, 44-point touches in the panels beside the 2D map, and the 3D
/// map's station pins touched no farther than their reach. The app target is
/// outside SwiftPM, so its files are read as text.
final class SheetsAndAuxPanelUIPolishTests: XCTestCase {
    private typealias HitTest = Map3DStationPinHitTest

    // MARK: - 3D station pins

    /// A pin without its name, drawn 24 by 24, its middle at the point.
    private func bare(_ id: String, _ x: Double, _ y: Double) -> HitTest.Body {
        HitTest.Body(id: id, footX: x, footY: y + 12, width: 24, height: 24)
    }

    func testAPinIsTouchedOver44PointsAndNoFarther() {
        XCTAssertEqual(HitTest.reach * 2, 44)
        let pin = [bare("a", 200, 300)]
        for (x, y) in [(200.0, 300.0), (178, 300), (222, 300), (200, 278), (200, 322), (222, 322)] {
            XCTAssertEqual(HitTest.pin(atX: x, y: y, among: pin), "a", "\(x), \(y)")
        }
        for (x, y) in [(177.5, 300.0), (222.5, 300), (200, 277.5), (200, 322.5), (260, 300), (900, 40)] {
            XCTAssertNil(HitTest.pin(atX: x, y: y, among: pin), "\(x), \(y)")
        }
        XCTAssertNil(HitTest.pin(atX: 200, y: 300, among: []))
    }

    func testAPinWithItsNameIsTouchedOverAllOfIt() {
        let named = [HitTest.Body(id: "a", footX: 200, footY: 312, width: 140, height: 24)]
        XCTAssertEqual(HitTest.pin(atX: 131, y: 300, among: named), "a", "its icon's end")
        XCTAssertEqual(HitTest.pin(atX: 269, y: 321, among: named), "a", "under its name's end")
        XCTAssertNil(HitTest.pin(atX: 271, y: 300, among: named))
        XCTAssertNil(HitTest.pin(atX: 200, y: 323, among: named))
    }

    /// Pins as close as the layout lets them stand: whichever is drawn last,
    /// the nearest to the finger is chosen, all over their touch areas.
    func testOfClosePinsTheNearestIsChosenWhateverTheirOrder() throws {
        let gap = Double(Map3DTransitMarks.minSeparationPoints)
        let pins = [bare("a", 100, 100), bare("b", 100 + gap, 100), bare("c", 100, 100 + gap), bare("d", 100 + gap, 100 + gap)]
        XCTAssertEqual(HitTest.pin(atX: 111, y: 100, among: pins), "a")
        XCTAssertEqual(HitTest.pin(atX: 111, y: 100, among: pins.reversed()), "a", "in b's and d's touch areas too")
        XCTAssertEqual(HitTest.pin(atX: 115, y: 124, among: pins), "d")
        for x in stride(from: 70.5, through: 160, by: 2) {
            for y in stride(from: 70.5, through: 160, by: 2) {
                let touched = pins.filter { $0.isTouched(atX: x, y: y) }
                for order in [pins, pins.reversed()] {
                    let id = HitTest.pin(atX: x, y: y, among: order)
                    XCTAssertEqual(id == nil, touched.isEmpty, "\(x), \(y)")
                    guard let chosen = pins.first(where: { $0.id == id }) else { continue }
                    let nearest = try XCTUnwrap(touched.map { $0.distanceSquared(toX: x, y: y) }.min())
                    XCTAssertEqual(chosen.distanceSquared(toX: x, y: y), nearest, "\(x), \(y)")
                }
            }
        }
    }

    func testAFingerOnAPinIsNotTakenByAnotherPinsMargin() {
        let named = HitTest.Body(id: "named", footX: 100, footY: 112, width: 120, height: 24)
        let other = bare("bare", 150, 126)
        // On the name, and nearer the other pin's middle than its own.
        XCTAssertEqual(HitTest.pin(atX: 145, y: 108, among: [named, other]), "named")
        // Where one covers the other, the one drawn over it is seen.
        let over = HitTest.Body(id: "over", footX: 126, footY: 112, width: 120, height: 24)
        XCTAssertEqual(HitTest.pin(atX: 100, y: 100, among: [named, over]), "over")
        XCTAssertEqual(HitTest.pin(atX: 50, y: 100, among: [named, over]), "named")
    }

    func testThePinsButtonsUseTheRule() throws {
        let view = try section(of: "Map3D/Map3DOverlayViews.swift", from: "struct Map3DTransitMarksView: View {")
        XCTAssertTrue(view.contains("onSelect(sizes.pin(at: tap.location, pressing: placed, among: state.marks))"))
        // The tap brings its place with it: a gesture beside the button's
        // tells it only after the button has acted.
        XCTAssertTrue(view.contains(".highPriorityGesture(\n"))
        XCTAssertFalse(view.contains(".simultaneousGesture("))
        XCTAssertTrue(view.contains("Map3DStationPinHitTest.leastDrawnWidth(named: placed.named)"))
        XCTAssertTrue(view.contains(".coordinateSpace(.named(Self.space))"))
        XCTAssertTrue(view.contains(#".accessibilityIdentifier("map3D.transit.\(placed.anchor.id)")"#))
        XCTAssertFalse(view.contains("CGSize(width: 44, height: 32)"), "a pin is drawn smaller than that")
    }

    // MARK: - One sheet at a time

    func testTheStartScreenOpensItsPagesThroughOneSheet() throws {
        let view = try source("StartView.swift")
        XCTAssertEqual(count(".sheet(", in: view), 1)
        XCTAssertEqual(count(".sheet(item:", in: view), 1)
        XCTAssertTrue(view.contains("private enum StartSheet: Identifiable {"))
        // The start screen's, and the New Game page's over it.
        XCTAssertEqual(count(".startSheets($activeSheet, launcher: launcher)", in: view), 2)
        let opened = view.replacingOccurrences(of: " }\n", with: "\n")
        let pages = try section(of: "StartView.swift", from: "private struct StartSheets: ViewModifier {")
        for page in [
            "settings", "help", "newGame", "achievements", "saves", "lessons", "demos", "whatsNew",
            "newGameOptions", "realWorld", "challenge",
        ] {
            XCTAssertEqual(count("activeSheet = .\(page)\n", in: opened), 1, page)
            XCTAssertEqual(count("        case .\(page):\n", in: pages), 1, page)
        }
    }

    func testClosingTheNewsMarksItRead() throws {
        let view = try source("StartView.swift")
        XCTAssertTrue(view.contains("if old == .whatsNew { launcher.dismissWhatsNew() }"))
        XCTAssertTrue(view.contains("if launcher.showsWhatsNew, activeSheet == nil { activeSheet = .whatsNew }"))
    }

    func testTheSettingsOpenTheirPagesThroughOneSheet() throws {
        let view = try source("SettingsView.swift")
        XCTAssertEqual(count(".sheet(", in: view), 1)
        XCTAssertEqual(count(".sheet(item: $activeSheet)", in: view), 1)
        XCTAssertTrue(view.contains("private enum SettingsSheet: Identifiable {"))
        for page in ["help", "dataSources", "mapUnlock(store)", "linkedPage(LinkedPage(url: url))", "soundHub(session)"] {
            XCTAssertEqual(count("activeSheet = .\(page)\n", in: view), 1, page)
        }
    }

    /// Decision 2102: a page that needs the store or the game is opened with
    /// it, so no page can be an empty sheet; its identity is still its name.
    func testNoSettingsPageCanBeEmpty() throws {
        let view = try source("SettingsView.swift")
        XCTAssertEqual(count("case mapUnlock(IAPStoreModel)\n", in: view), 1)
        XCTAssertEqual(count("case soundHub(GameSession)\n", in: view), 1)
        XCTAssertEqual(count("case .mapUnlock: \"mapUnlock\"\n", in: view), 1)
        XCTAssertEqual(count("case .soundHub: \"soundHub\"\n", in: view), 1)
        let start = try XCTUnwrap(view.range(of: "    private func sheetContent(_ sheet: SettingsSheet) -> some View {\n"))
        let end = try XCTUnwrap(view.range(of: "\n    }\n", range: start.upperBound..<view.endIndex))
        let pages = view[start.upperBound..<end.lowerBound]
        XCTAssertTrue(pages.contains("case .mapUnlock(let store):"))
        XCTAssertTrue(pages.contains("case .soundHub(let session):"))
        for left in ["if ", "guard ", "EmptyView"] { XCTAssertFalse(pages.contains(left), left) }
    }

    // MARK: - 44 points in the panels beside the map

    func testTheTouchHelpersReach44Points() throws {
        let panel = try source("ControlPanel.swift")
        let helper = try section(of: "ControlPanel.swift", from: "    func touchSized() -> some View {")
        XCTAssertTrue(helper.contains("frame(minWidth: 44, minHeight: 44)\n            .contentShape(Rectangle())"))
        XCTAssertTrue(panel.contains("frame(minHeight: 44 - 2 * BorderedButtonPadding.vertical)"))
    }

    func testTheStationPairsFoldIsTouchedOver44Points() throws {
        let drawer = try source("StationPairDrawer.swift")
        let fold = try button("map.stationPair.fold", in: drawer)
        XCTAssertTrue(fold.contains(".buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 32, height: 32)))"))
    }

    func testTheTrainCardsButtonsAreTouchedOver44Points() throws {
        let train = try source("TrainControls.swift")
        for id in ["train.timetable", "train.sell", "train.motion", "train.type"] {
            XCTAssertTrue(try button(id, in: train).contains(".touchSized()"), id)
        }
        for id in ["train.runAllAssigned", "train.assignLine"] {
            XCTAssertTrue(try button(id, in: train).contains(".borderedTouchSized()"), id)
        }
        for id in ["train.fleetOverview", "train.picker", "train.restoreFactory"] {
            XCTAssertTrue(try button(id, in: train).contains(".frame(minHeight: 44)"), id)
        }
        XCTAssertTrue(try button("train.follow", in: train).contains(".buttonStyle(TouchTargetButtonStyle("))
        for label in ["Reverse", "Take Off", "Off Line", "Stop", "Run"] {
            let start = try XCTUnwrap(train.range(of: "Label(\"\(label)\", systemImage:"), label)
            let lines = train[start.lowerBound...].components(separatedBy: "\n").prefix(3)
            XCTAssertTrue(lines.contains { $0.hasSuffix(".borderedTouchSized()") }, label)
        }
        XCTAssertTrue(train.contains(".frame(width: 44, height: 36)"), "a heading, with its style's 4 above and below")
        XCTAssertFalse(train.contains(".frame(width: 36, height: 28)"))
    }

    func testTheToolsButtonsAreTouchedOver44Points() throws {
        let panel = try source("ControlPanel.swift")
        for id in [
            "ferry.follow", "ferry.remove", "bus.turnOnRoads", "bus.undoStop", "road.undoCell", "road.clear",
            "bus.city.edit", "bus.city.follow", "bus.city.close",
        ] {
            XCTAssertTrue(try button(id, in: panel).contains(".touchSized()"), id)
        }
        XCTAssertTrue(try button("ferry.undo", in: panel).contains(".borderedTouchSized()"))
        let real = try XCTUnwrap(panel.range(of: "session.traceRealFerry(real)"))
        XCTAssertTrue(panel[real.upperBound...].prefix(600).contains(".borderedTouchSized()"))
        // A zone's button: the label's 36 and the style's 4 above and below.
        XCTAssertTrue(panel.contains(".frame(maxWidth: .infinity, minHeight: 36)"))
        XCTAssertFalse(panel.contains("minHeight: 34)"))
    }

    /// The banner's chips are drawn 24 high: held to a reach of 4 they were
    /// touched over 32.
    func testTheBannersChipsAreTouchedOver44PointsAndApart() throws {
        let banner = try section(of: "ControlPanel.swift", from: "struct StatusBanner: View {")
        XCTAssertFalse(banner.contains("reach:"))
        XCTAssertEqual(count("TouchTargetButtonStyle(size: BannerChip.size)", in: banner), 4)
        XCTAssertTrue(try source("ControlPanel.swift").contains("static let size = CGSize(width: 44, height: 23)"))
        // The ✕ reaches 9 down and the row under it 10.5 up.
        XCTAssertTrue(banner.contains("VStack(alignment: .leading, spacing: 20) {"))
    }

    // MARK: -

    private func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/\(name)"), encoding: .utf8)
    }

    /// From `start` to the end of the declaration it opens: the first line
    /// closed at the same indentation.
    private func section(of name: String, from start: String) throws -> String {
        let text = try source(name)
        let from = try XCTUnwrap(text.range(of: start), start)
        let indentation = start.prefix { $0 == " " }
        let end = try XCTUnwrap(text.range(of: "\n\(indentation)}\n", range: from.upperBound..<text.endIndex), start)
        return String(text[from.lowerBound..<end.upperBound])
    }

    /// The button or menu whose accessibility identifier is `id`: from the
    /// last one begun before it to the identifier.
    private func button(_ id: String, in text: String) throws -> String {
        let end = try XCTUnwrap(text.range(of: ".accessibilityIdentifier(\"\(id)\")"), id)
        let before = text[..<end.lowerBound]
        let starts = ["Button {\n", "Button(role: .destructive) {\n", "Menu {\n"].compactMap {
            before.range(of: $0, options: .backwards)?.lowerBound
        }
        // A menu's rows are buttons too: the menu begins before them.
        let start = try XCTUnwrap(id == "train.picker" || id == "train.assignLine"
            ? before.range(of: "Menu {\n", options: .backwards)?.lowerBound : starts.max(), id)
        return String(before[start...])
    }

    private func count(_ part: String, in text: String) -> Int {
        text.components(separatedBy: part).count - 1
    }
}
