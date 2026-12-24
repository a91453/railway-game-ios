import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1947: the 3D camera's cone on the network overview, and the way
/// from a line on the overview to its page in the lines panel and back. The
/// app's target does not build on Linux, so its views are read as text.
@MainActor
final class MiniMapConeAndLinesPanelTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let region = WorldRegion(minX: 0, minY: 0, maxX: 40_000 * metre, maxY: 40_000 * metre)
    private static let size = ScreenSize(width: 390, height: 300)
    private static let first = LineID(rawValue: 1)
    private static let second = LineID(rawValue: 2)

    private func pose(x: Double, y: Double, heading: Double = 0, fieldOfView: Double = .pi / 3, metres: Double = 2_000) -> MiniMapCameraPose {
        MiniMapCameraPose(position: .init(x: x * Self.metre, y: y * Self.metre), heading: heading,
                          horizontalFieldOfView: fieldOfView, viewRadiusWorld: metres * Self.metre)
    }

    /// 20 km across the middle of the map: 268 points for 20 km.
    private var projection: NetworkOverviewProjection {
        NetworkOverviewProjection(region: Self.region, size: Self.size, showing: WorldRegion(
            minX: 10_000 * Self.metre, minY: 10_000 * Self.metre, maxX: 30_000 * Self.metre, maxY: 30_000 * Self.metre
        ))
    }

    private func assertPoint(_ point: ScreenPoint, _ x: Double, _ y: Double, _ label: String, line: UInt = #line) {
        XCTAssertEqual(point.x, x, accuracy: 1e-6, label, line: line)
        XCTAssertEqual(point.y, y, accuracy: 1e-6, label, line: line)
    }

    // MARK: - The cone

    func testTheConeStandsWhereTheOverviewDrawsThatPlace() throws {
        var view = projection
        for (label, next) in [("framed", view), ("zoomed", view.zoomed(by: 3)), ("dragged", view.zoomed(by: 3).panned(byX: 40, y: -25))] {
            view = next
            let pose = pose(x: 20_500, y: 19_600)
            let cone = try XCTUnwrap(view.cameraCone(for: pose), label)
            let at = view.screenPoint(of: pose.position)
            assertPoint(cone.apex, at.x, at.y, label)
            XCTAssertEqual(cone.radius, min(2_000 * Self.metre * view.pointsPerUnit, MiniMapCameraCone.radiusBounds(for: view.size).upperBound),
                           accuracy: 1e-6, label)
        }
    }

    func testTheConeOpensTheWayTheCameraLooks() throws {
        let view = projection
        let edge = sin(Double.pi / 6), ahead = cos(Double.pi / 6)
        // North is up and east is right; the edges run clockwise.
        let cases: [(String, Double, forward: (Double, Double), first: (Double, Double), last: (Double, Double))] = [
            ("north", 0, (0, -1), (-edge, -ahead), (edge, -ahead)),
            ("east", .pi / 2, (1, 0), (ahead, -edge), (ahead, edge)),
            ("south", .pi, (0, 1), (edge, ahead), (-edge, ahead)),
            ("west", -.pi / 2, (-1, 0), (-ahead, edge), (-ahead, -edge)),
            ("west, a turn on", 3.5 * .pi, (-1, 0), (-ahead, edge), (-ahead, -edge)),
        ]
        for (label, heading, forward, first, last) in cases {
            let cone = try XCTUnwrap(view.cameraCone(for: pose(x: 20_000, y: 20_000, heading: heading)), label)
            let r = cone.radius, middle = cone.arcPoints[cone.arcPoints.count / 2]
            assertPoint(middle, cone.apex.x + r * forward.0, cone.apex.y + r * forward.1, "\(label): ahead")
            assertPoint(try XCTUnwrap(cone.arcPoints.first), cone.apex.x + r * first.0, cone.apex.y + r * first.1, "\(label): left edge")
            assertPoint(try XCTUnwrap(cone.arcPoints.last), cone.apex.x + r * last.0, cone.apex.y + r * last.1, "\(label): right edge")
        }
    }

    func testTheConeIsCutAtTheEdgeOfTheView() throws {
        let view = projection
        let visible = view.visibleRegion
        // Just inside the top trailing corner, looking out of it.
        let near = pose(x: visible.maxX / Self.metre - 100, y: visible.minY / Self.metre + 100, heading: .pi / 4, metres: 8_000)
        let cone = try XCTUnwrap(view.cameraCone(for: near))
        XCTAssertGreaterThanOrEqual(cone.polygon.count, 3)
        for point in [cone.apex] + cone.arcPoints + cone.polygon {
            XCTAssertTrue((-1e-6...view.size.width + 1e-6).contains(point.x), "\(point)")
            XCTAssertTrue((-1e-6...view.size.height + 1e-6).contains(point.y), "\(point)")
        }
    }

    /// A dot held at the edge would say the camera is where it is not.
    func testNoConeWithTheCameraOutOfView() {
        let view = projection
        let visible = view.visibleRegion
        let middle = 20_000.0, past = 100.0
        XCTAssertNil(view.cameraCone(for: pose(x: visible.minX / Self.metre - past, y: middle)))
        XCTAssertNil(view.cameraCone(for: pose(x: visible.maxX / Self.metre + past, y: middle)))
        XCTAssertNil(view.cameraCone(for: pose(x: middle, y: visible.minY / Self.metre - past)))
        XCTAssertNil(view.cameraCone(for: pose(x: middle, y: visible.maxY / Self.metre + past)))
        XCTAssertNotNil(view.zoomed(by: 0.5).cameraCone(for: pose(x: visible.maxX / Self.metre + past, y: middle)), "zoomed out to it")
    }

    func testNoConeForAPoseThatSaysNothing() {
        let view = projection
        XCTAssertNil(view.cameraCone(for: pose(x: .nan, y: 20_000)))
        XCTAssertNil(view.cameraCone(for: pose(x: 20_000, y: .infinity)))
        XCTAssertNil(view.cameraCone(for: pose(x: 20_000, y: 20_000, heading: .nan)))
        XCTAssertNil(view.cameraCone(for: pose(x: 20_000, y: 20_000, fieldOfView: 0)))
        XCTAssertNil(view.cameraCone(for: pose(x: 20_000, y: 20_000, metres: -1)))
        XCTAssertNil(view.cameraCone(for: pose(x: 20_000, y: 20_000, metres: .infinity)))
        // A view not measured yet has a point a side, and no crash.
        let unmeasured = NetworkOverviewProjection(region: Self.region, size: ScreenSize(width: 0, height: .nan))
        XCTAssertLessThanOrEqual(unmeasured.cameraCone(for: pose(x: 20_000, y: 20_000))?.radius ?? 0, 1)
    }

    // MARK: - To a line's page and back

    /// Two lines over one track, and a third with a single stop.
    private func session() throws -> GameSession {
        let track = TestLine(tiles: 9, row: 1)
        var world = try makeWorld(width: 9_216, height: 4_096, balance: 1_000_000, speed: .normal)
        try track.build(in: &world)
        var stops: [StationID] = []
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5)] {
            stops.append(try track.buildStation(named: name, beside: x, at: 0, in: &world))
        }
        try world.createLine(named: "Main", stops: stops)
        try world.createLine(named: "Short", stops: [stops[0], stops[1]])
        return GameSession(world: world)
    }

    func testDetailsOpensTheLinesOwnPage() throws {
        let session = try session()
        XCTAssertTrue(session.opensLinePages)
        XCTAssertTrue(session.openLineFromOverview(Self.second))
        XCTAssertEqual(session.openedLine?.id, Self.second)
        XCTAssertEqual(session.selectedLineID, Self.second)
        XCTAssertEqual(LinesPanelPage.path([], opened: session.openedLine != nil), [.line])
        // Back to the overview and on to another line.
        XCTAssertTrue(session.openLineFromOverview(Self.first))
        XCTAssertEqual(session.openedLine?.id, Self.first)
    }

    func testDetailsOpensNothingForALineThatIsGone() throws {
        let session = try session()
        XCTAssertFalse(session.openLineFromOverview(LineID(rawValue: 99)))
        XCTAssertNil(session.openedLineID)
        XCTAssertEqual(session.selectedLineID, Self.first)
    }

    /// The lines panel is one form then, with no page to open.
    func testNoDetailsWhileALineIsPickedOrTheTutorialLeads() throws {
        let picking = try session()
        picking.startPickingLineStops(announces: false)
        XCTAssertFalse(picking.opensLinePages)
        XCTAssertFalse(picking.openLineFromOverview(Self.second))
        XCTAssertNil(picking.openedLineID)

        let learning = try session()
        learning.startTutorial()
        XCTAssertNotNil(learning.tutorial)
        XCTAssertFalse(learning.opensLinePages)
        XCTAssertFalse(learning.openLineFromOverview(Self.second))
    }

    /// It is asked without the world, and must agree with the panel's rule.
    func testOpensLinePagesAgreesWithTheLinesPanel() throws {
        let session = try session()
        XCTAssertEqual(session.opensLinePages, session.linesPanelListsLinesFirst)
        session.startPickingLineStops(announces: false)
        XCTAssertEqual(session.opensLinePages, session.linesPanelListsLinesFirst)
    }

    func testOnlyALineTheOverviewDrawsIsOfferedThere() throws {
        let map = MiniMap(world: try session().world)
        XCTAssertTrue(NetworkOverviewLineLink.shows(Self.first, on: map))
        XCTAssertTrue(NetworkOverviewLineLink.shows(Self.second, on: map))
        XCTAssertFalse(NetworkOverviewLineLink.shows(LineID(rawValue: 99), on: map))
        XCTAssertFalse(NetworkOverviewLineLink.shows(Self.first, on: nil), "the map is not worked out yet")
        XCTAssertFalse(NetworkOverviewLineLink.shows(Self.first, on: MiniMap(region: Self.region)))
        XCTAssertNotEqual(map.overviewFocus(line: Self.second), map.overviewFocus(), "the shorter line is framed alone")
    }

    // MARK: - The words

    func testTheButtonsAreNamedInEveryLanguage() {
        for language in DisplayLanguage.allCases {
            XCTAssertFalse(NetworkOverviewLineLink.detailsTitle(in: language).isEmpty)
            XCTAssertTrue(NetworkOverviewLineLink.detailsLabel(line: "Main", in: language).contains("Main"))
            XCTAssertTrue(NetworkOverviewLineLink.overviewLabel(line: "Main", in: language).contains("Main"))
        }
        XCTAssertEqual(NetworkOverviewLineLink.overviewTitle(in: .english), "Show on Network Overview")
        XCTAssertEqual(NetworkOverviewLineLink.overviewTitle(in: .traditionalChinese), "在路網全覽看這條線")
        XCTAssertEqual(NetworkOverviewLineLink.overviewTitle(in: .japanese), "路線網マップでこの路線を見る")
    }

    /// Three buttons share a narrow panel: the overview has its own short
    /// name for the 2D map's "Passenger load".
    func testTheLayersNamesAreShort() {
        for language in DisplayLanguage.allCases {
            for mode in NetworkOverviewLayers.offered {
                let title = NetworkOverviewLayers.title(of: mode, in: language)
                XCTAssertLessThanOrEqual(title.count, title.allSatisfy(\.isASCII) ? 10 : 6, "\(title)")
            }
        }
    }

    // MARK: - The views

    private func source(_ file: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/\(file)"), encoding: .utf8)
    }

    /// From `opening` to the first closing brace at its own indentation.
    private func declaration(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let indent = String((text[..<start.lowerBound].components(separatedBy: "\n").last ?? "").prefix { $0 == " " })
        let end = try XCTUnwrap(text.range(of: "\n\(indent)}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    func testTheOverviewDrawsTheConeInAViewOfItsOwn() throws {
        let text = try source("MiniMapView.swift")
        let map = try declaration("private struct NetworkOverviewMap: View", in: text)
        XCTAssertTrue(map.contains("NetworkOverviewCamera(projection: projection)"))
        XCTAssertFalse(map.contains("Map3DMiniMapState"), "the camera moving must not draw the whole map again")
        let camera = try declaration("private struct NetworkOverviewCamera: View", in: text)
        XCTAssertTrue(camera.contains("projection.cameraCone(for: pose)"))
        XCTAssertFalse(camera.contains("setActive(false)"), "the corner map, back by then, would be left without the camera")
    }

    /// The names are whole or not there, never cut: "Populat…" stood on a
    /// phone on its side with the text at its largest.
    func testTheLayersNamesAreNeverCut() throws {
        let text = try source("MiniMapView.swift")
        let page = try declaration("private struct NetworkOverviewMapPage: View", in: text)
        XCTAssertTrue(page.contains("ViewThatFits(in: .horizontal)"))
        XCTAssertTrue(page.contains(".fixedSize()"))
        XCTAssertFalse(page.contains("minimumScaleFactor"))
        XCTAssertTrue(page.contains(".accessibilityShowsLargeContentViewer"))
        XCTAssertFalse(page.contains("ForEach("), "CRASH101: not in a ViewThatFits")
        for mode in NetworkOverviewLayers.offered {
            XCTAssertTrue(page.contains("layerButton(.\(mode.rawValue),"), "\(mode) has its button")
        }
        XCTAssertEqual(page.components(separatedBy: "isOn: shown == .").count - 1, NetworkOverviewLayers.offered.count)
    }

    func testTheFocusedLineLeadsToItsPageAndBackToEveryLine() throws {
        let text = try source("MiniMapView.swift")
        let details = try declaration("private func detailsButton", in: text)
        XCTAssertTrue(details.contains("if session.openLineFromOverview(line) { screen.panel = .lines }"))
        XCTAssertTrue(details.contains("NetworkOverviewLineLink.detailsLabel"))
        XCTAssertTrue(details.contains("networkOverview.focusedLine.details"))
        let all = try declaration("private func allLinesButton", in: text)
        XCTAssertTrue(all.contains("state.line = nil"))
        XCTAssertTrue(all.contains("\"networkOverview.focusedLine\""))
        XCTAssertTrue(try declaration("private struct FocusedLineCapsule", in: text).contains(".frame(minHeight: 44)"))
    }

    func testALinesPageOpensTheOverviewAtIt() throws {
        let page = try declaration("private func lineSummarySection", in: try source("LinesPanel.swift"))
        XCTAssertTrue(page.contains("if let overview, NetworkOverviewLineLink.shows(line.id, on: overview.map)"))
        XCTAssertTrue(page.contains("overview.open(on: screen, line: line.id)"))
        XCTAssertTrue(page.contains("NetworkOverviewLineLink.overviewLabel"))
        XCTAssertTrue(page.contains("line.summary.networkOverview"))
    }
}
