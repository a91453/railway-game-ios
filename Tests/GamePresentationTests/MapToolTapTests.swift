import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1859 (UI-D2): one rule says which tool a tap goes to, on the 2D
/// map, the 3D map and the network overview.
@MainActor
final class MapToolTapTests: XCTestCase {
    private static let reach: Int64 = 512

    private func session() throws -> GameSession {
        GameSession(world: try makeWorld(width: 64 * Land.cellLength, height: 64 * Land.cellLength, balance: 10_000_000, speed: .paused))
    }

    func testEveryToolHasOneAnswer() {
        let expected: [(ConstructionTool, MapToolTap)] = [
            (.select, .select), (.train, .select), (.network, .network), (.building, .building), (.bus, .bus),
        ]
        XCTAssertEqual(Set(expected.map(\.0)), Set(ConstructionTool.allCases))
        for (tool, tap) in expected {
            XCTAssertEqual(MapToolTap.route(tool: tool, isChoosingMapTile: false), tap)
            // Buying land comes before any tool.
            XCTAssertEqual(MapToolTap.route(tool: tool, isChoosingMapTile: true), .buyLand)
            // Picking a line's stations comes before both.
            for buys in [false, true] {
                XCTAssertEqual(MapToolTap.route(tool: tool, isChoosingMapTile: buys, picksStations: true), .select)
            }
        }
    }

    /// Every mode of the network tool takes the tap through the shared rule
    /// as it does called straight.
    func testEveryNetworkModeTakesTheTap() throws {
        for mode in NetworkToolMode.allCases {
            let routed = try session(), direct = try session()
            for session in [routed, direct] {
                session.selectTool(.network)
                session.setNetworkMode(mode)
            }
            let place = PlanPoint(x: 9_000, y: 9_000)
            XCTAssertTrue(routed.tapChosenTool(at: place, reach: Self.reach))
            direct.tapNetwork(at: place, reach: Self.reach)
            XCTAssertEqual(routed.networkStart, direct.networkStart, "\(mode)")
            XCTAssertEqual(routed.cablewayDraft, direct.cablewayDraft, "\(mode)")
            XCTAssertEqual(routed.message, direct.message, "\(mode)")
        }
    }

    func testBuildingAndItsModesTakeTheTap() throws {
        let place = PlanPoint(x: 9_000, y: 9_000)
        let session = try session()
        session.selectTool(.building)
        XCTAssertTrue(session.tapChosenTool(at: place, reach: Self.reach))
        XCTAssertNotNil(session.buildingPreview)
        session.choose(.zoning)
        session.zoningZone = .residential
        XCTAssertTrue(session.tapChosenTool(at: place, reach: Self.reach))
        XCTAssertEqual(session.world.zones.cells.count, 1, "a tap zones its cell")
    }

    func testNoToolLeavesTheTapToTheMap() throws {
        let session = try session()
        XCTAssertFalse(session.tapChosenTool(at: PlanPoint(x: 9_000, y: 9_000), reach: Self.reach))
        session.selectTool(.network)
        XCTAssertFalse(session.tapChosenTool(at: PlanPoint(x: 9_000, y: 9_000), reach: Self.reach, picksStations: true))
        XCTAssertNil(session.networkStart, "beside the lines panel a tap picks stations")
    }

    /// Both maps ask the rule and keep no list of their own.
    func testBothMapsAskTheRule() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views")
        for file in ["MapView.swift", "Map3D/Map3DPreviewScreen.swift"] {
            let text = try String(contentsOf: views.appendingPathComponent(file), encoding: .utf8)
            XCTAssertTrue(text.contains("session.tapChosenTool(at: "), file)
            for own in ["session.tapNetwork(", "session.tapBuildingTool(", "session.tapBusTool(", "session.tapMapExpansion("] {
                XCTAssertFalse(text.contains(own), "\(file) calls \(own) itself")
            }
        }
    }
}
