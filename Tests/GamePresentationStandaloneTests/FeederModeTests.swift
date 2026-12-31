import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2303: buses, cable cars and ferries are one tool, on the 2D map
/// and on the 3D map.
@MainActor
final class FeederModeTests: XCTestCase {
    private func session() -> GameSession {
        GameSession(world: GameWorld.newGame(balance: Money(1_000_000_000)), language: .traditionalChinese)
    }

    func testTheTransitToolListsBusesCableCarsAndFerries() {
        let session = session()
        XCTAssertEqual(session.feederModes, [.buses, .cableways, .ferries, .roads])
        XCTAssertEqual(session.feederModes.map { $0.title(in: .traditionalChinese) }, ["公車", "纜車", "渡輪", "道路"])
        XCTAssertEqual(session.trackModes, [.build, .platform, .remove, .passingLoop, .depot], "the cable car is not the track's")
        for mode in FeederMode.allCases {
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                XCTAssertFalse(mode.title(in: language).isEmpty)
            }
        }
    }

    func testEachModeIsTheToolTheMapAlwaysHad() {
        let session = session()
        XCTAssertNil(session.feederMode)
        session.choose(.bus)
        XCTAssertEqual(session.feederMode, .buses)
        for mode in FeederMode.allCases {
            session.setFeederMode(mode)
            XCTAssertEqual(session.feederMode, mode)
            XCTAssertTrue(session.isChosen(.bus), "\(mode)")
            XCTAssertFalse(session.isChosen(.network), "\(mode)")
        }
        session.setFeederMode(.ferries)
        XCTAssertEqual(session.busMode, .ferries)
        session.setFeederMode(.cableways)
        XCTAssertEqual(session.tool, .network)
        XCTAssertEqual(session.networkMode, .cableway)
    }

    func testTheNetworkOpensOnItsTrackAfterACableCar() {
        let session = session()
        session.setFeederMode(.cableways)
        session.choose(.network)
        XCTAssertTrue(session.isChosen(.network))
        XCTAssertEqual(session.networkMode, .build)
        // By another way into the network than its button.
        session.setFeederMode(.cableways)
        session.selectTool(.select)
        session.selectTool(.network)
        XCTAssertEqual(session.networkMode, .build)
    }

    /// Put away and opened again, the transit tool is where it was.
    func testTheTransitToolOpensOnWhatItPutDownLast() {
        let session = session()
        for mode in FeederMode.allCases {
            session.setFeederMode(mode)
            session.selectTool(.select)
            session.choose(.bus)
            XCTAssertEqual(session.feederMode, mode)
        }
        session.setFeederMode(.cableways)
        session.choose(.bus)
        XCTAssertEqual(session.feederMode, .cableways, "chosen again, it stays")
    }

    /// Decision 2356: reopening the build bar enters through `.network` first
    /// (`BuildToolRail`), which resets `networkMode` to `.build` without
    /// forgetting that the Transit tool last put down cable cars.
    func testTransitRemembersCableCarAfterReopeningBuildBar() {
        let session = session()
        session.setFeederMode(.cableways)
        session.selectTool(.select)
        session.choose(.network)
        XCTAssertTrue(session.isChosen(.network))
        XCTAssertEqual(session.networkMode, .build)
        session.choose(.bus)
        XCTAssertEqual(session.feederMode, .cableways)
        XCTAssertTrue(session.isChosen(.bus))
        // Switching to another feeder mode replaces that memory.
        session.setFeederMode(.ferries)
        session.selectTool(.select)
        session.choose(.network)
        session.choose(.bus)
        XCTAssertEqual(session.feederMode, .ferries)
    }

    func testTheTutorialAndTheLessonsHaveNoTransit() throws {
        let tutorial = GameSession(world: GameWorld.newGame(balance: Money(1_000_000_000)), language: .english)
        tutorial.startTutorial()
        XCTAssertNotNil(tutorial.tutorial)
        XCTAssertEqual(tutorial.feederModes, [])
        tutorial.setFeederMode(.cableways)
        XCTAssertNil(tutorial.feederMode)
    }

    // MARK: The 3D map

    func testTransitIsInTheBuildingBarNotUnderMore() {
        let session = session()
        XCTAssertEqual(session.map3DQuickBuildTools, [.track, .station, .city, .bus, .remove, .train])
        XCTAssertFalse(session.map3DMoreTools.contains { $0.isFeeder })
        for tool in [Map3DQuickBuildTool.bus, .cableway] {
            session.chooseMap3DTool(tool)
            XCTAssertEqual(session.map3DQuickBuildTool, tool)
            XCTAssertTrue(tool.isFeeder)
            XCTAssertTrue(tool.showsBackdrop, "the map still marks the shore and the roads")
        }
        // From the cable car's bar to the ferries, as its segment does.
        session.chooseMap3DTool(.bus)
        session.setFeederMode(.ferries)
        XCTAssertEqual(session.map3DQuickBuildTool, .bus)
        XCTAssertEqual(session.feederMode, .ferries)
        session.leaveMap3DTool()
        XCTAssertNil(session.map3DQuickBuildTool)
    }

    /// Six tools stay on a 375-point phone, and a phone on its side has no
    /// wider a bar than five took.
    func testTheBarNamesItsToolWhereItFits() {
        let names = [DisplayLanguage.english, .traditionalChinese, .japanese].flatMap { language in
            Map3DQuickBuildTool.main.map { $0.title(in: language) }
        }
        for name in names {
            for width in [375.0, 390, 402, 430] where Map3DBuildBarFit.names(name, width: width, isNarrow: true, textHeight: 12) {
                XCTAssertLessThanOrEqual(Map3DBuildBarFit.toolsWidth(naming: name, textHeight: 12) + 88 + 24, width, "\(name) on \(width)")
            }
            XCTAssertTrue(Map3DBuildBarFit.names(name, width: 1_024, isNarrow: false, textHeight: 12), name)
        }
        for name in ["鋪軌", "接駁"] {
            XCTAssertTrue(Map3DBuildBarFit.names(name, width: 375, isNarrow: true, textHeight: 12), name)
            XCTAssertTrue(Map3DBuildBarFit.names(name, width: 712, isNarrow: false, textHeight: 12), name)
        }
        XCTAssertFalse(Map3DBuildBarFit.names("Lay track", width: 375, isNarrow: true, textHeight: 12))
        XCTAssertFalse(Map3DBuildBarFit.names("鋪軌", width: 390, isNarrow: true, textHeight: 18), "larger text")
    }

    // MARK: The views

    private func view(_ file: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views").appendingPathComponent(file), encoding: .utf8)
    }

    func testTheViewsKeepTheirIdentifiersAndOfferTheThreeWaysIn() throws {
        let controls = try view("NetworkControls.swift")
        XCTAssertTrue(controls.contains(#".accessibilityIdentifier("bus.mode")"#))
        XCTAssertTrue(controls.contains("session.trackModes"))
        let overlays = try view("Map3D/Map3DOverlayViews.swift")
        for id in ["map3D.manage.transit", "map3D.buildBar.bus", "map3D.buildBar.transitMode"] {
            XCTAssertEqual(overlays.components(separatedBy: "\"\(id)\"").count, 2, id)
        }
        XCTAssertTrue(try view("LinesPanel.swift").contains(#"identifier: "line.cars""#))
        XCTAssertTrue(try view("TrainControls.swift").contains(#"identifier: "train.consist""#))
        XCTAssertTrue(try view("ControlPanel.swift").contains(#"screen.panel = .economy"#))
    }
}
