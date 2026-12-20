import Foundation
import GameCore
import GamePresentation
import XCTest

/// ARCHITECTURE decision 1606: four-track service lane route selection,
/// per-lane platform lists, and map preview hookup in the lines panel.
@MainActor
final class QuadRoutePanelTests: XCTestCase {
    private static let main = LineID(rawValue: 1)
    private static let quadRows: [Int64] = [4_096, 4_352, 4_608, 4_864]
    private static let quadColumns: [Int64] = [1_024, 5_120, 9_216, 13_312, 17_408, 21_504]

    private func quadWorld() throws -> GameWorld {
        var world = try makeWorld(width: 24_576, height: 10_240, balance: 100_000_000, speed: .normal)
        for y in Self.quadRows {
            for x in Self.quadColumns { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        }
        func node(_ row: Int, _ column: Int) -> TrackNodeID { .node(row * 6 + column + 1) }
        for row in Self.quadRows.indices {
            for index in 0..<5 { try world.buildTrackEdge(from: node(row, index), to: node(row, index + 1)) }
        }
        let (north, south) = (Self.quadRows[0], Self.quadRows[1])
        try world.buildTrackEdge(from: node(0, 1), to: node(1, 2), curve: .cubic(PlanPoint(x: 7_168, y: north), PlanPoint(x: 7_168, y: south)))
        try world.buildTrackEdge(from: node(1, 2), to: node(0, 3), curve: .cubic(PlanPoint(x: 11_264, y: south), PlanPoint(x: 11_264, y: north)))
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 3_072, y: 8_192)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 19_456, y: 8_192)).id
        for row in Self.quadRows.indices {
            try world.addTrackPlatform(a, on: edge(row, 0), from: 1_024, to: 3_072)
            try world.addTrackPlatform(b, on: edge(row, 4), from: 1_024, to: 3_072)
        }
        try world.createLine(named: "Quad", stops: [a, b])
        return world
    }

    private func edge(_ row: Int, _ index: Int) -> TrackEdgeID { .edge(row * 5 + index + 1) }

    private func preference(_ world: GameWorld, row: Int, east: Bool = true, lane: RunLane?) throws -> LineRoutePreference {
        let stop = try XCTUnwrap(world.line(id: Self.main)?.stops[east ? 1 : 0])
        let targetEdge = edge(row, east ? 4 : 0)
        let platform = try XCTUnwrap(world.network.platforms(of: stop).first { $0.edge == targetEdge })
        let walk = (east ? Array(0..<5) : (0..<5).reversed()).map { index in
            TrackTraversal(edge: edge(row, index), direction: east ? .forward : .backward)
        }
        return LineRoutePreference(from: east ? 0 : 1, to: east ? 1 : 0, tracks: walk, platform: platform, lane: lane)
    }

    func testServiceLineDetectsRouteLanesAndDefaultLane() throws {
        var world = try quadWorld()
        let unlaned = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertFalse(unlaned.hasRouteLanes)
        XCTAssertNil(unlaned.defaultRouteLane)

        try world.setLineRoutePreferences(Self.main, to: [try preference(world, row: 0, lane: .express)])
        let expressOnly = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertTrue(expressOnly.hasRouteLanes)
        XCTAssertEqual(expressOnly.defaultRouteLane, .express)

        try world.setLineRoutePreferences(Self.main, to: [
            try preference(world, row: 0, lane: .express),
            try preference(world, row: 1, lane: .local),
        ])
        let both = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertTrue(both.hasRouteLanes)
        XCTAssertEqual(both.defaultRouteLane, .local)
    }

    func testSetSelectedLineRouteEditsEachLaneIndependentlyAndPreviewsThatLane() throws {
        var world = try quadWorld()
        try world.setLineRoutePreferences(Self.main, to: [
            try preference(world, row: 0, lane: .express),
            try preference(world, row: 1, lane: .local),
            try preference(world, row: 2, lane: nil),
        ])
        let session = GameSession(world: world)
        session.selectLine(Self.main)

        // Update only `.express` to row 3; `.local` and `nil` must stay untouched.
        let unlanedChoiceOnRow3 = try preference(session.world, row: 3, lane: nil)
        session.setSelectedLineRoute(from: 0, to: 1, preference: unlanedChoiceOnRow3, lane: .express)
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        XCTAssertEqual(session.routePreviewRequest, .init(line: Self.main, pattern: nil, from: 0, to: 1, lane: .express))
        XCTAssertEqual(session.routePreview?.trackNumbers, (0..<5).map { 3 * 5 + $0 + 1 })
        XCTAssertEqual(session.routePreview?.laneText(in: .english), "Fast trains' tracks")

        let routes = try XCTUnwrap(session.world.line(id: Self.main)?.routePreferences)
        XCTAssertEqual(routes.first(where: { $0.lane == .express })?.platform.edge, edge(3, 4))
        XCTAssertEqual(routes.first(where: { $0.lane == .local })?.platform.edge, edge(1, 4))
        XCTAssertEqual(routes.first(where: { $0.lane == nil })?.platform.edge, edge(2, 4))

        // Clearing `.local` removes only `.local`.
        session.setSelectedLineRoute(from: 0, to: 1, preference: nil, lane: .local)
        let afterClear = try XCTUnwrap(session.world.line(id: Self.main)?.routePreferences)
        XCTAssertNil(afterClear.first(where: { $0.lane == .local }))
        XCTAssertEqual(afterClear.first(where: { $0.lane == .express })?.platform.edge, edge(3, 4))
        XCTAssertEqual(afterClear.first(where: { $0.lane == nil })?.platform.edge, edge(2, 4))
    }

    func testLinePanelMemoAndPlatformListsStayScopedToRequestedLane() throws {
        var world = try quadWorld()
        try world.setLineRoutePreferences(Self.main, to: [
            try preference(world, row: 0, lane: .express),
            try preference(world, row: 2, lane: nil),
        ])
        let session = GameSession(world: world)
        session.selectLine(Self.main)
        let memo = LinePanelMemo()

        // Express has its own route; local has no own preference and surfaces shared fallbackText.
        let expressLeg = memo.routeLeg(Self.main, from: 0, to: 1, pattern: nil, lane: .express, of: session)
        let localLeg = memo.routeLeg(Self.main, from: 0, to: 1, pattern: nil, lane: .local, of: session)
        let sharedLeg = memo.routeLeg(Self.main, from: 0, to: 1, pattern: nil, lane: nil, of: session)

        XCTAssertEqual(expressLeg.selected?.lane, .express)
        XCTAssertNil(expressLeg.fallbackText)
        XCTAssertEqual(expressLeg.platforms?.entries.count, 1)

        XCTAssertNil(localLeg.selected)
        XCTAssertEqual(localLeg.fallbackText, sharedLeg.selectedText)
        XCTAssertNil(localLeg.platforms)

        XCTAssertEqual(sharedLeg.selected?.lane, nil)
        XCTAssertNil(sharedLeg.fallbackText)

        // Adding an alternate platform to `.express` keeps `.local` and `nil` unchanged.
        let stationB = try XCTUnwrap(session.world.line(id: Self.main)?.stops[1])
        let altPlatform = try XCTUnwrap(session.world.network.platforms(of: stationB).first { $0.edge == edge(1, 4) })
        session.addSelectedLinePlatform(altPlatform, from: 0, to: 1, lane: .express)
        let expressAfter = memo.routeLeg(Self.main, from: 0, to: 1, pattern: nil, lane: .express, of: session)
        XCTAssertEqual(expressAfter.platforms?.entries.map(\.platform.edge), [edge(0, 4), edge(1, 4)])
        let sharedAfter = memo.routeLeg(Self.main, from: 0, to: 1, pattern: nil, lane: nil, of: session)
        XCTAssertEqual(sharedAfter.platforms?.entries.map(\.platform.edge), [edge(2, 4)])
    }

    func testLinesPanelSourceWiresLaneSelectorAndLaneText() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let panel = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/LinesPanel.swift"), encoding: .utf8)
        XCTAssertTrue(panel.contains("line.hasRouteLanes"))
        XCTAssertTrue(panel.contains(".accessibilityIdentifier(\"line.route.lane\")"))
        XCTAssertTrue(panel.contains("RoutePreview.laneText(lane, in: language)"))
        XCTAssertTrue(panel.contains("drawn.laneText(in: language)"))
        XCTAssertTrue(panel.contains(#"language.text("Service tracks", "依車種分線")"#))
        XCTAssertTrue(panel.contains(#"language.text("Automatic route", "自動選路")"#))
        XCTAssertFalse(panel.contains(#"Text("Automatic route")"#))
        XCTAssertEqual(RoutePreview.laneText(.express, in: .english), "Fast trains' tracks")
        XCTAssertEqual(RoutePreview.laneText(.express, in: .traditionalChinese), "快車線")
        XCTAssertEqual(RoutePreview.laneText(.express, in: .japanese), "急行線")
        XCTAssertEqual(RoutePreview.laneText(.local, in: .traditionalChinese), "慢車線")
        XCTAssertEqual(RoutePreview.laneText(.local, in: .japanese), "緩行線")
        XCTAssertEqual(DisplayLanguage.japanese.text("Service tracks", "依車種分線"), "種別ごとの走行線")
        XCTAssertEqual(DisplayLanguage.japanese.text("Automatic route", "自動選路"), "自動進路")
        XCTAssertNil(RoutePreview.laneText(nil, in: .english))
    }
}
