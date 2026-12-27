import Foundation
import GameCore
@testable import GamePresentation
import Observation
import XCTest

/// Decision 1840 (UI-B): the 3D map's layout (``MapStageHUD``), its five
/// tools, the figures of a panel open over it, the camera a "show me" asks
/// for, and, read as text because the app's target does not build on Linux,
/// that the 3D map shows every panel of the game.
final class MapStageHUDTests: XCTestCase {
    // MARK: - The three layouts

    func testTheLayoutOfEachWindow() {
        let windows: [(width: Double, height: Double, mode: MapStageHUD.Mode, what: String)] = [
            (669, 951, .portraitPhone, "an unfolded iPhone Duo, 11 points short of a side panel"),
            (680, 480, .wide, "the smallest wide window"),
            (852, 393, .landscapePhone, "an iPhone on its side, wide but low"),
            (1024, 768, .wide, "an iPad on its side"),
            (679, 480, .portraitPhone, "a point too narrow"),
            (680, 479, .landscapePhone, "a point too low"),
            (667, 375, .landscapePhone, "a small iPhone on its side: low before narrow"),
            (390, 844, .portraitPhone, "an iPhone upright"),
            (932, 430, .landscapePhone, "the largest iPhone on its side"),
            (744, 1133, .wide, "an iPad mini upright"),
        ]
        for window in windows {
            XCTAssertEqual(MapStageHUD.mode(width: window.width, height: window.height), window.mode,
                           "\(window.width)×\(window.height): \(window.what)")
            XCTAssertEqual(MapStageHUD(width: window.width, height: window.height).mode, window.mode)
        }
    }

    /// The same 680 points as the 2D map's panels (decision 1260) and the
    /// Android app, so one window is laid out one way on both maps.
    func testTheBreakpointsAreTheSidePanels() {
        XCTAssertEqual(MapStageHUD.wideMinimumWidth, 680)
        XCTAssertEqual(MapStageHUD.regularMinimumHeight, 480)
        for width in stride(from: 320.0, through: 1400, by: 1) {
            let tall = MapStageHUD(width: width, height: 900).mode
            XCTAssertEqual(tall == .wide, SidePanelWidth.placement(screenWidth: width, compactHeight: false) == .trailing, "\(width)")
        }
    }

    func testWhereTheControlsStand() {
        let portrait = MapStageHUD(mode: .portraitPhone), landscape = MapStageHUD(mode: .landscapePhone), wide = MapStageHUD(mode: .wide)
        XCTAssertEqual([portrait, landscape, wide].map(\.toolsInColumn), [false, true, false])
        // The small map keeps out of the tools' column.
        XCTAssertEqual([portrait, landscape, wide].map(\.miniMapLeads), [false, true, false])
        XCTAssertEqual([portrait, landscape, wide].map(\.companyBarHasOwnRow), [true, false, false])
    }

    // MARK: - Panels

    func testOnlyThePanelsUsedWithTheMapStandBesideIt() {
        func beside(_ mode: MapStageHUD.Mode) -> [MapStageHUD.PanelKind] {
            MapStageHUD.PanelKind.allCases.filter { MapStageHUD(mode: mode).standsBeside($0) }
        }
        XCTAssertEqual(beside(.portraitPhone), [], "every panel is a sheet on a narrow screen")
        XCTAssertEqual(beside(.landscapePhone), [.linesList])
        XCTAssertEqual(beside(.wide), [.linesList, .station])
    }

    func testTheSidePanelIsAtMost380PointsAnd45PercentOfTheWidth() {
        let wide = MapStageHUD(mode: .wide)
        XCTAssertEqual(wide.sidePanelWidth(safeWidth: 1024), 380)
        XCTAssertEqual(wide.sidePanelWidth(safeWidth: 1366), 380)
        XCTAssertEqual(wide.sidePanelWidth(safeWidth: 680), 306)
        for width in stride(from: 680.0, through: 1400, by: 1) {
            let panel = wide.sidePanelWidth(safeWidth: width)
            XCTAssertLessThanOrEqual(panel, 380, "\(width)")
            XCTAssertLessThanOrEqual(panel, width * 0.45, "\(width)")
        }
        XCTAssertLessThanOrEqual(MapStageHUD(mode: .landscapePhone).sidePanelWidth(safeWidth: 734), 300)
    }

    // MARK: - The five tools

    func testTheFiveToolsAndTheirIdentifiers() {
        XCTAssertEqual(MapStageHUD.Tool.allCases, [.lines, .stations, .build, .trains, .camera])
        XCTAssertEqual(MapStageHUD.Tool.allCases.map(\.accessibilityIdentifier), [
            "map3D.manage.lines", "map3D.manage.stations", "map3D.manage.build", "map3D.manage.trains", "map3D.manage.camera",
        ])
        XCTAssertEqual(MapStageHUD.Tool.allCases.map { $0.title(in: .traditionalChinese) }, ["路線", "車站", "建造", "列車", "鏡頭"])
        XCTAssertEqual(MapStageHUD.Tool.allCases.filter(\.unfolds), [.build, .camera])
        XCTAssertEqual(MapStageHUD.minimumTouchTarget, 44)
    }

    func testEveryToolIsNamedInJapanese() {
        for tool in MapStageHUD.Tool.allCases {
            XCTAssertNotEqual(tool.title(in: .japanese), tool.title(in: .english), "\(tool)")
        }
    }

    func testTheToolsShowIconsAloneAtLargeText() {
        XCTAssertFalse(MapStageHUD.showsIconsOnly(isAccessibilitySize: false, textScale: 1))
        XCTAssertFalse(MapStageHUD.showsIconsOnly(isAccessibilitySize: false, textScale: 1.29))
        XCTAssertTrue(MapStageHUD.showsIconsOnly(isAccessibilitySize: false, textScale: 1.3))
        XCTAssertTrue(MapStageHUD.showsIconsOnly(isAccessibilitySize: true, textScale: 1))
    }

    func testTheStationsToolNeverOpensAnEmptyPage() {
        XCTAssertEqual(MapStageHUD.stationsAction(stationCount: 0), .build)
        XCTAssertEqual(MapStageHUD.stationsAction(stationCount: 1), .panel)
    }

    // MARK: - A place to be shown

    func testAPlaceAloneKeepsTheCamerasDistance() {
        let request = CameraRequest(location: PlanPoint(x: 0, y: 0), serial: 1)
        XCTAssertNil(request.distance3D(viewport: (400, 800)))
    }

    func testARegionIsShownWhole() throws {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        func distance(across: Double, down: Double, viewport: (width: Float, height: Float)) throws -> Double {
            let region = WorldRegion(minX: 0, minY: 0, maxX: across * metre, maxY: down * metre)
            return Double(try XCTUnwrap(CameraRequest(location: PlanPoint(x: 0, y: 0), serial: 1, region: region).distance3D(viewport: viewport)))
        }
        for viewport: (width: Float, height: Float) in [(390, 844), (852, 393)] {
            for (across, down) in [(2_000.0, 300.0), (300.0, 2_000.0)] {
                let away = try distance(across: across, down: down, viewport: viewport)
                let tall = 2 * away * tan(Double(Map3DCamera.fieldOfView) / 2)
                let wide = tall * Double(viewport.width) / Double(viewport.height)
                XCTAssertGreaterThan(tall, down, "\(viewport)")
                XCTAssertGreaterThan(wide, across, "\(viewport)")
            }
        }
        // Within what the camera can do, a point and the whole island.
        XCTAssertEqual(try distance(across: 0, down: 0, viewport: (390, 844)), Double(Map3DCamera.nearest))
        XCTAssertEqual(try distance(across: 400_000, down: 400_000, viewport: (390, 844)), Double(Map3DCamera.farthest))
    }

    // MARK: - The figures of a panel over the 3D map

    private final class Told: @unchecked Sendable {
        var value = false
    }

    @MainActor
    private func tellsWorldReaders(_ session: GameSession, of change: () -> Void) -> Bool {
        let told = Told()
        withObservationTracking { _ = session.world } onChange: { told.value = true }
        change()
        return told.value
    }

    @MainActor
    func testAPanelOverTheThreeDMapIsToldOfAChangeOnce() throws {
        let session = GameSession(world: try makeWorld(speed: .normal))
        session.setMap3DOpen(true)
        session.refreshPanelsOverMap3D()
        XCTAssertFalse(tellsWorldReaders(session) { session.togglePause() }, "the covered 2D map still waits")
        XCTAssertTrue(tellsWorldReaders(session) { session.refreshPanelsOverMap3D() }, "the open panel is told")
        XCTAssertFalse(tellsWorldReaders(session) { session.refreshPanelsOverMap3D() }, "nothing new, nothing told")
        // Closing the 3D map still brings the 2D map up to date.
        XCTAssertTrue(tellsWorldReaders(session) { session.setMap3DOpen(false) })
        session.togglePause()
        XCTAssertFalse(tellsWorldReaders(session) { session.refreshPanelsOverMap3D() }, "the 2D map needs no help")
    }

    // MARK: - Source contracts

    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    /// `file` without its comments' lines.
    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// The text from `opening` to the first line after it that is `closing`.
    private func block(_ opening: String, to closing: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: opening), opening)
        let end = try XCTUnwrap(text.range(of: closing, range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.lowerBound])
    }

    func testBothMapsShowTheGamesPanelsFromOneListWithNothingLeftOut() throws {
        let content = try source("ContentView.swift")
        let panels = try block("struct GamePanelContent: View {", to: "\n}\n", in: content)
        XCTAssertFalse(panels.contains("default:"), "a new panel must not build until it shows something")
        XCTAssertFalse(panels.contains("EmptyView()"))
        let declared = try block("enum Panel: String, Identifiable {", to: "var id: Self", in: content)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("case ") }
            .flatMap { $0.dropFirst(5).components(separatedBy: ", ") }
        XCTAssertEqual(declared.count, 19)
        for panel in declared {
            XCTAssertTrue(panels.contains("case .\(panel):"), "GamePanelContent shows .\(panel)")
        }

        let map3D = try source("Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(map3D.contains("GamePanelContent(panel: panel, session: session, launcher: launcher, audio: audio, screen: map3DScreen)"))
        let sheet = try block("private func in3DPanelSheet(", to: "\n    }\n", in: map3D)
        XCTAssertFalse(sheet.contains("default:"), "the 3D map's sheet has no empty page")
        XCTAssertFalse(sheet.contains("EmptyView()"))
        XCTAssertTrue(content.contains("GamePanelContent(panel: panel, session: session, launcher: launcher, audio: audio, screen: screen)"))
    }

    /// On the 3D map only readers of `map3DWorld` are told of a change, so
    /// the leaves that also stand there read it.
    func testTheStatusBarsLeavesOnTheThreeDMapAreToldOfChanges() throws {
        let hud = try source("HUDView.swift")
        for leaf in ["struct HUDCash: View {", "struct HUDRequestsButton: View {", "struct SpeedControl: View {"] {
            let body = try block(leaf, to: "\n}\n", in: hud)
            XCTAssertTrue(body.contains("onMap3D ? session.map3DWorld.clock : nil"), leaf)
        }
        let bar = try block("struct Map3DCompanyBar: View {", to: "\n}\n", in: hud)
        XCTAssertTrue(bar.contains(#".environment(\.onMap3D, true)"#))
        for read in ["session.world", "session.map3DWorld", "session.shownClock"] {
            XCTAssertFalse(bar.contains(read), "Map3DCompanyBar reads \(read): read it in a view of its own (decision 377)")
        }
        for part in ["HUDCash(", "HUDRequestsButton(", "HUDSightsButton(", "HUDNewsBell(", "GameMenu("] {
            XCTAssertTrue(bar.contains(part), part)
        }
        // Decision 2303: the star, in the same games as on the 2D map.
        let star = try block("private struct HUDSightsButton: View {", to: "\n}\n", in: hud)
        XCTAssertTrue(star.contains("if session.showsSightsButton {"))
        XCTAssertTrue(star.contains("screen.panel = .tourism"))
    }

    func testTheThreeDMapKeepsItsIdentifiersAndTakesTheCameraOver() throws {
        let map3D = try source("Map3D/Map3DPreviewScreen.swift")
        for id in ["map3D.close", "map3D.build", "map3D.speed", "map3D.view"] {
            XCTAssertTrue(map3D.contains("\"\(id)\""), id)
        }
        let overlays = try source("Map3D/Map3DOverlayViews.swift")
        for id in ["map3D.manage.track", "map3D.manage.station", "map3D.manage.city", "map3D.manage.transit"] {
            XCTAssertEqual(overlays.components(separatedBy: "\"\(id)\"").count, 2, id)
        }
        XCTAssertTrue(map3D.contains(".onChange(of: session.cameraRequest)"), "a \"show me\" flies the 3D camera")
        XCTAssertTrue(map3D.contains("request.distance3D(viewport: current.viewport)"))
        XCTAssertTrue(map3D.contains("MapStageHUD(width: Double(stageSize.width), height: Double(stageSize.height))"))
    }

    // MARK: - Decision 2303: one Build, and nothing over the building bar

    func testTheCornerHasBuildOnlyWhereThereAreNoFiveTools() {
        XCTAssertFalse(MapStageHUD.cornerHasBuild(canManage: true, isTutorial: false))
        XCTAssertTrue(MapStageHUD.cornerHasBuild(canManage: true, isTutorial: true), "the tutorial builds on the 2D map")
        XCTAssertTrue(MapStageHUD.cornerHasBuild(canManage: false, isTutorial: false))
    }

    func testTheCornerHasTheCamerasButtonsNeitherBesideTheDockNorWhileBuilding() {
        XCTAssertTrue(MapStageHUD.cornerHasLookButtons(offersThem: true, showsDock: false, isBuilding: false))
        XCTAssertFalse(MapStageHUD.cornerHasLookButtons(offersThem: true, showsDock: true, isBuilding: false), "under the dock's camera")
        XCTAssertFalse(MapStageHUD.cornerHasLookButtons(offersThem: true, showsDock: false, isBuilding: true))
        XCTAssertFalse(MapStageHUD.cornerHasLookButtons(offersThem: false, showsDock: false, isBuilding: false))
    }

    func testTheWordsNameTheDocksBuildAsItIsLabelled() {
        let advice = StationMasterAdvice.buildTrack
        XCTAssertEqual(MapStageHUD.namingTheDocksBuild(advice.text(in: .traditionalChinese), in: .traditionalChinese), "歡迎！點鐵鎚「建造」，鋪一段軌道吧。")
        for language in [DisplayLanguage.english, .japanese] {
            XCTAssertEqual(MapStageHUD.namingTheDocksBuild(advice.text(in: language), in: language), advice.text(in: language))
            XCTAssertTrue(advice.text(in: language).contains(MapStageHUD.Tool.build.title(in: language)), "\(language)")
        }
        for need in [FirstLineNeed.stations(0), .stations(1)] {
            let detail = MapStageHUD.namingTheDocksBuild(need.detail(in: .traditionalChinese), in: .traditionalChinese)
            XCTAssertTrue(detail.contains("「建造」") && !detail.contains("「建設」"), detail)
        }
    }

    /// The message and the building bar's words stand in one column.
    func testWhileBuildingTheMessageStandsOverTheBuildingBar() throws {
        let map3D = try source("Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(map3D.contains("showsMessages: quickBuildTool == nil,"))
        XCTAssertTrue(map3D.contains("if !screenshotClean, showsMessages {"))
        let bottom = try block("private struct Map3DBottomBarStack<", to: "\n}\n", in: map3D)
        let bar = try XCTUnwrap(bottom.range(of: "Map3DBuildBar("))
        XCTAssertTrue(bottom[..<bar.lowerBound].contains("StatusBanner(session: session, announces: false)"))
    }

    func testAFleetRowFollowsItsTrainOverTheThreeDMap() throws {
        let fleet = try source("FleetOverviewSheet.swift")
        XCTAssertTrue(fleet.contains("if onMap3D, train.position != nil { session.followTrain(train.id) }"))
    }

    // MARK: - Decision 1903: following and driving

    func testFollowingPutsTheMapsOwnToolsAwayAndLettingGoBringsThemBack() {
        for mode in MapStageHUD.Mode.allCases {
            let hud = MapStageHUD(mode: mode)
            XCTAssertTrue(hud.ownControls(isFollowing: false, isDriving: false).showsTools)
            XCTAssertFalse(hud.ownControls(isFollowing: false, isDriving: false).joinsClockToSpeed)
            for (following, driving) in [(true, false), (true, true), (false, true)] {
                let own = hud.ownControls(isFollowing: following, isDriving: driving)
                XCTAssertFalse(own.showsTools, "\(mode)")
                XCTAssertEqual(own.joinsClockToSpeed, mode == .landscapePhone, "\(mode)")
            }
        }
        XCTAssertEqual(MapStageHUD.Mode.allCases.filter { MapStageHUD(mode: $0).joinsSpeedToBar }, [.landscapePhone, .wide])
    }

    /// The top and the bottom rows are two layers, each held to its own
    /// edge and never higher than the screen: as one column, what stood at
    /// the bottom pushed the top row off a phone on its side.
    func testTheTopAndBottomRowsAreHeldToTheirOwnEdges() throws {
        let map3D = try source("Map3D/Map3DPreviewScreen.swift")
        let rows = try block("Group {\n            TopBar(host: self, now: now)", to: ".padding(CGFloat(HUDMargins.edge))", in: map3D)
        XCTAssertTrue(rows.contains("\n            BottomBar(host: self, now: now)\n        }\n"))
        // Each is a view of its own (decision 2271).
        for (name, stack, edge) in [("topBar", "Map3DTopBarStack(", "top"), ("bottomBar", "Map3DBottomBarStack(", "bottom")] {
            XCTAssertTrue(map3D.contains("var body: some View { host.\(name)(now) }"), name)
            let row = try block("private func \(name)(_ now: Moment)", to: "\n    }\n", in: map3D)
            XCTAssertTrue(row.contains(stack), name)
            XCTAssertTrue(row.contains(".frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .\(edge))"), edge)
            XCTAssertFalse(row.contains("Spacer()"), edge)
        }
    }

    // MARK: - Decision 1997: the compass

    /// Turned from north, the compass is on the map in every layout, with
    /// the dock (which has the look buttons then) and without it.
    func testTheCompassIsOnTheMapWheneverItIsTurnedFromNorth() {
        func place(_ mode: MapStageHUD.Mode, hasLookButtons: Bool) -> MapStageHUD.CompassPlace? {
            MapStageHUD(mode: mode).compassPlace(
                facesNorth: false, isFollowing: false, isDriving: false, hasLookButtons: hasLookButtons, isScreenshotClean: false
            )
        }
        // With the dock.
        XCTAssertEqual(place(.portraitPhone, hasLookButtons: false), .ownRow, "the company bar is right under the buttons")
        XCTAssertEqual(place(.landscapePhone, hasLookButtons: false), .underButtons)
        XCTAssertEqual(place(.wide, hasLookButtons: false), .underButtons)
        // Without it: building, picking a line's stations, a tour.
        XCTAssertEqual(place(.portraitPhone, hasLookButtons: true), .besideLookButtons)
        XCTAssertEqual(place(.landscapePhone, hasLookButtons: true), .underButtons)
        XCTAssertEqual(place(.wide, hasLookButtons: true), .besideLookButtons)
    }

    func testTheCompassIsAwayFacingNorthFollowingDrivingAndInACleanScreenshot() {
        for mode in MapStageHUD.Mode.allCases {
            let hud = MapStageHUD(mode: mode)
            for bits in 0..<32 {
                let on = (0..<5).map { bits & (1 << $0) != 0 }
                let place = hud.compassPlace(
                    facesNorth: on[0], isFollowing: on[1], isDriving: on[2], hasLookButtons: on[3], isScreenshotClean: on[4]
                )
                XCTAssertEqual(place == nil, on[0] || on[1] || on[2] || on[4], "\(mode) \(on)")
            }
        }
    }

    /// The only compass is the one on the map: not a second in the dock's
    /// camera row, and each of its places is drawn.
    func testTheCompassIsDrawnOnTheMapAndNotInTheDock() throws {
        let map3D = try source("Map3D/Map3DPreviewScreen.swift")
        let button = "Map3DCompassButton(state: compass, language: language)"
        let dock = try block("private func dock(language: DisplayLanguage)", to: "private var openTool", in: map3D)
        XCTAssertFalse(dock.contains("Map3DCompassButton"))
        let bar = try block("private struct Map3DTopBarStack<", to: "private struct Map3DHangsBelow", in: map3D)
        XCTAssertEqual(bar.components(separatedBy: button).count, map3D.components(separatedBy: button).count)
        for place in MapStageHUD.CompassPlace.allCases {
            XCTAssertTrue(bar.contains("if compassPlace == .\(place) {"), "\(place)")
        }
        // Whether it is there does not wait on the dock.
        let call = try block("Map3DTopBarStack(\n", to: "Map3DBottomBarStack(", in: map3D)
        XCTAssertFalse(call.contains("showsCompass"))
        let overlays = try source("Map3D/Map3DOverlayViews.swift")
        let compass = try block("struct Map3DCompassButton: View {", to: "private func needle", in: overlays)
        for part in [".accessibilityLabel(", ".accessibilityHint(", "\"map3D.compass\"", "turnNorth?(reduceMotion)", "width: 44, height: 44"] {
            XCTAssertTrue(compass.contains(part), part)
        }
    }

    // MARK: - Decision 1857: stable stage geometry probes

    func testGeometryQuantizationCollapsesSubPixelDriftAndClampsInvalidValues() {
        XCTAssertEqual(MapStageHUD.quantizedLength(466.0), 466)
        XCTAssertEqual(MapStageHUD.quantizedLength(466.0000000000001), 466)
        XCTAssertEqual(MapStageHUD.quantizedLength(465.99999999999994), 466)
        XCTAssertEqual(MapStageHUD.quantizedLength(-3.2), 0)
        XCTAssertEqual(MapStageHUD.quantizedLength(.nan), 0)
        XCTAssertEqual(MapStageHUD.quantizedLength(.infinity), 0)

        let a = MapStageHUD.quantizedSize(width: 678.0, height: 466.0)
        let b = MapStageHUD.quantizedSize(width: 678.0000000000001, height: 466.0000000000001)
        XCTAssertEqual(a.width, b.width)
        XCTAssertEqual(a.height, b.height)
        XCTAssertEqual(MapStageHUD(width: a.width, height: a.height).mode, .landscapePhone)

        let insets = MapStageHUD.quantizedInsets(top: 82.0000000000001, leading: -0.0001, bottom: 0.4, trailing: 23.6)
        XCTAssertEqual(insets.top, 82)
        XCTAssertEqual(insets.leading, 0)
        XCTAssertEqual(insets.bottom, 0)
        XCTAssertEqual(insets.trailing, 24)
    }

    /// Decision 1857: `Map3DPreviewScreen` measures stage size, screen width,
    /// and reserved insets on a child-free `Color.clear` probe (with the HUD
    /// in `.overlay`) and quantizes every geometry probe to whole points so
    /// HUD padding and sub-pixel drift cannot form a re-layout loop.
    func testTheThreeDMapMeasuresStageGeometryOnAChildFreeQuantizedProbe() throws {
        let map3D = try source("Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(map3D.contains(".onGeometryChange(for: EdgeInsets.self) { Self.quantized($0.reservedRegionInsets) }"))
        XCTAssertTrue(map3D.contains(".onGeometryChange(for: CGFloat.self) { Self.quantized($0.size.width) }"))
        XCTAssertTrue(map3D.contains(".onGeometryChange(for: CGSize.self) { Self.quantized($0.size) }"))
        XCTAssertFalse(map3D.contains(".onGeometryChange(for: EdgeInsets.self) { $0.reservedRegionInsets }"))
        XCTAssertFalse(map3D.contains(".onGeometryChange(for: CGSize.self) { $0.size }"))
        let probeStart = try XCTUnwrap(map3D.range(of: "Color.clear\n            .onGeometryChange(for: EdgeInsets.self)"))
        let overlayStart = try XCTUnwrap(map3D.range(of: ".overlay { Stage(host: self, now: now) }", range: probeStart.upperBound..<map3D.endIndex))
        let probeBlock = String(map3D[probeStart.lowerBound..<overlayStart.lowerBound])
        XCTAssertTrue(probeBlock.contains("reservedRegionInsets"), "reserved insets measured before overlay")
        XCTAssertTrue(probeBlock.contains("stageSize = $0"), "stage size measured before overlay")
    }
}
