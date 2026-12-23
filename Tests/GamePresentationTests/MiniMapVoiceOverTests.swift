import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1775: VoiceOver summary and 3 × 3 sector + line jump actions for
/// the overview map (`MiniMap` / `MiniMapView`).
final class MiniMapVoiceOverTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func marks(_ points: [MiniMap.WorldPoint]) -> [MiniMap.StationMark] {
        points.enumerated().map { index, point in
            MiniMap.StationMark(id: StationID(rawValue: index + 1), name: "Station \(index + 1)", point: point)
        }
    }

    func testSectorDividesRegionIntoThreeByThreeGridWithFixedBoundaries() {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 900, maxY: 900)
        let samples: [(MiniMap.WorldPoint, MiniMapVoiceOver.Sector)] = [
            (.init(x: 150, y: 150), .northwest),
            (.init(x: 450, y: 150), .north),
            (.init(x: 750, y: 150), .northeast),
            (.init(x: 150, y: 450), .west),
            (.init(x: 450, y: 450), .centre),
            (.init(x: 750, y: 450), .east),
            (.init(x: 150, y: 750), .southwest),
            (.init(x: 450, y: 750), .south),
            (.init(x: 750, y: 750), .southeast),
            // Exact 1/3 and 2/3 boundaries belong deterministically to middle/far sectors.
            (.init(x: 0, y: 0), .northwest),
            (.init(x: 300, y: 300), .centre),
            (.init(x: 600, y: 600), .southeast),
            (.init(x: 900, y: 900), .southeast),
            // Out-of-bounds points clamp to edge sectors.
            (.init(x: -50, y: -20), .northwest),
            (.init(x: 1_200, y: 1_500), .southeast),
        ]
        for (point, expected) in samples {
            XCTAssertEqual(MiniMapVoiceOver.sector(of: point, in: region), expected, "\(point)")
        }

        // Degenerate zero-span region or non-finite coordinate falls back safely to centre.
        let flat = WorldRegion(minX: 100, minY: 100, maxX: 100, maxY: 100)
        XCTAssertEqual(MiniMapVoiceOver.sector(of: .init(x: 100, y: 100), in: flat), .centre)
        XCTAssertEqual(MiniMapVoiceOver.sector(of: .init(x: .nan, y: 450), in: region), .centre)
    }

    func testTargetsOmitEmptySectorsPreserveOrderAndCapLinesAtTwelve() {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 900, maxY: 900)
        let nwStation = MiniMap.WorldPoint(x: 100, y: 100)
        let seStation = MiniMap.WorldPoint(x: 800, y: 800)
        let centreTrack = MiniMap.Segment(from: .init(x: 420, y: 440), to: .init(x: 480, y: 460))

        // Build 15 lines, including two sharing the same name to prove target IDs stay unique.
        var lines: [MiniMap.Line] = []
        var lineNames: [LineID: String] = [:]
        for index in 1...15 {
            let id = LineID(rawValue: index)
            let mid = MiniMap.WorldPoint(x: Double(index * 50), y: 450)
            lines.append(MiniMap.Line(id: id, color: nil, stops: [nwStation, mid, seStation]))
            lineNames[id] = index <= 2 ? "Shared Express" : "Line \(index)"
        }

        let map = MiniMap(
            region: region,
            track: [centreTrack],
            lines: lines,
            stationMarks: Self.marks([nwStation, seStation]),
            lineNames: lineNames
        )

        let targets = MiniMapVoiceOver.targets(map: map, language: .english)
        // 3 populated sectors (NW, centre, SE) + 12 capped lines = 15 targets.
        XCTAssertEqual(targets.count, 3 + MiniMapVoiceOver.maximumLineTargets)
        XCTAssertEqual(Set(targets.map(\.id)).count, targets.count, "Every target must have a unique ID even with duplicate line names")

        // Populated sectors appear first in fixed NW..SE order; empty sectors are omitted.
        XCTAssertEqual(targets[0].name, "Go to the northwest")
        XCTAssertEqual(targets[1].name, "Go to the centre")
        XCTAssertEqual(targets[2].name, "Go to the southeast")
        XCTAssertEqual(MiniMapVoiceOver.sector(of: targets[0].point, in: region), .northwest)
        XCTAssertEqual(MiniMapVoiceOver.sector(of: targets[1].point, in: region), .centre)
        XCTAssertEqual(MiniMapVoiceOver.sector(of: targets[2].point, in: region), .southeast)

        // First 12 lines follow in map.lines order, targeting the middle stop.
        XCTAssertEqual(targets[3].name, "Go to Shared Express")
        XCTAssertEqual(targets[4].name, "Go to Shared Express")
        XCTAssertNotEqual(targets[3].id, targets[4].id)
        XCTAssertEqual(targets[3].point, MiniMap.WorldPoint(x: 50, y: 450))
        XCTAssertEqual(targets[5].name, "Go to Line 3")
        XCTAssertEqual(targets[5].point, MiniMap.WorldPoint(x: 150, y: 450))
        XCTAssertEqual(targets.last?.name, "Go to Line 12")
    }

    func testMiniMapPopulatesLineNamesInSyncAndAsyncBuilds() async throws {
        var world = try makeWorld(width: 9_000, height: 9_000, balance: 100_000)
        let alpha = try world.buildStation(named: "Alpha", at: TestLine.centre(1, 1))
        let beta = try world.buildStation(named: "Beta", at: TestLine.centre(5, 5))
        let gamma = try world.buildStation(named: "Gamma", at: TestLine.centre(7, 7))
        let mainLine = try world.createLine(named: "Coastal Express", stops: [alpha.id, beta.id, gamma.id])
        let ringLine = try world.createLine(named: "Harbour Loop", stops: [alpha.id, beta.id, gamma.id])
        try world.setLineRing(ringLine.id, to: true)

        let syncMap = MiniMap(world: world)
        let built = await MiniMap.build(world: world)
        let asyncMap = try XCTUnwrap(built)
        XCTAssertEqual(syncMap, asyncMap)
        XCTAssertEqual(syncMap.lineNames[mainLine.id], "Coastal Express")
        XCTAssertEqual(syncMap.lineNames[ringLine.id], "Harbour Loop")

        let lineTargets = MiniMapVoiceOver.targets(map: syncMap, language: .english)
            .filter { $0.id.hasPrefix("line.") }
        XCTAssertEqual(lineTargets.count, 2)
        XCTAssertEqual(lineTargets.map(\.name), ["Go to Coastal Express", "Go to Harbour Loop"])
        let expectedMiddle = MiniMap.WorldPoint(x: Double(beta.location.x), y: Double(beta.location.y))
        XCTAssertEqual(lineTargets[0].point, expectedMiddle)
        XCTAssertEqual(lineTargets[1].point, expectedMiddle)
    }

    func testSummaryAndTargetsTranslateInAllThreeLanguagesWithoutEnglishFallback() {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 900, maxY: 900)
        let lineID = LineID(rawValue: 1)
        let map = MiniMap(
            region: region,
            lines: [MiniMap.Line(id: lineID, color: nil, stops: [.init(x: 100, y: 100), .init(x: 450, y: 450)])],
            stationMarks: Self.marks([.init(x: 100, y: 100), .init(x: 450, y: 450)]),
            lineNames: [lineID: "Main"]
        )

        // With looking point
        let looking = MiniMap.WorldPoint(x: 450, y: 450)
        XCTAssertEqual(
            MiniMapVoiceOver.summary(map: map, looking: looking, language: .english),
            "Stations: 2. Lines: 1. Showing the centre."
        )
        XCTAssertEqual(
            MiniMapVoiceOver.summary(map: map, looking: looking, language: .traditionalChinese),
            "車站 2 個，路線 1 條，目前顯示中央。"
        )
        XCTAssertEqual(
            MiniMapVoiceOver.summary(map: map, looking: looking, language: .japanese),
            "駅 2、路線 1。中央を表示中。"
        )

        // Without looking point
        XCTAssertEqual(MiniMapVoiceOver.summary(map: map, looking: nil, language: .english), "Stations: 2. Lines: 1.")
        XCTAssertEqual(MiniMapVoiceOver.summary(map: map, looking: nil, language: .traditionalChinese), "車站 2 個，路線 1 條。")
        XCTAssertEqual(MiniMapVoiceOver.summary(map: map, looking: nil, language: .japanese), "駅 2、路線 1。")

        // All 9 sectors translate cleanly to Japanese without falling back to English.
        for sector in MiniMapVoiceOver.Sector.allCases {
            let en = sector.title(in: .english)
            let ja = sector.title(in: .japanese)
            XCTAssertNotEqual(ja, en, "Sector \(sector) fell back to English in Japanese")
        }

        // Jump action labels and MiniMapView prompts translate cleanly in Japanese.
        let jaTargets = MiniMapVoiceOver.targets(map: map, language: .japanese)
        XCTAssertEqual(jaTargets.map(\.name), ["北西へ移動", "中央へ移動", "Mainへ移動"])
        XCTAssertEqual(DisplayLanguage.japanese.text("Overview map", "小地圖"), "ミニマップ")
        XCTAssertEqual(DisplayLanguage.japanese.text("Use the actions to move the map.", "用動作移動地圖。"), "アクションで地図を移動できます。")
        XCTAssertEqual(DisplayLanguage.japanese.text("From \(0) to \(750)", "從 \(0) 到 \(750)"), "0から750まで")
    }

    func testMiniMapViewExposesVoiceOverElementAndCustomActions() throws {
        let source = try String(
            contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/MiniMapView.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(source.contains(".accessibilityHidden(true)"), "MiniMapView canvas must not hide from VoiceOver")
        XCTAssertTrue(source.contains(".accessibilityElement()"))
        XCTAssertTrue(source.contains("MiniMapVoiceOver.summary("))
        XCTAssertTrue(source.contains(".accessibilityActions {"))
        XCTAssertTrue(source.contains("MiniMapVoiceOver.targets("))
    }

    /// Decision 1847: the network overview says what it shows and moves by
    /// actions as the small map does, and every station and line on it is a
    /// row of a list as well.
    func testTheNetworkOverviewSpeaksAndHasItsListsForVoiceOver() throws {
        let source = try String(
            contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/MiniMapView.swift"),
            encoding: .utf8
        )
        let start = try XCTUnwrap(source.range(of: "private struct NetworkOverviewMap: View {"))
        let map = source[start.lowerBound...]
        for piece in [".accessibilityElement()", "MiniMapVoiceOver.summary(", ".accessibilityActions {", "MiniMapVoiceOver.targets("] {
            XCTAssertTrue(map.contains(piece), piece)
        }
        for id in ["networkOverview.station", "networkOverview.line"] {
            XCTAssertTrue(source.contains(".accessibilityIdentifier(\"\(id)\")"), id)
        }
        XCTAssertEqual(DisplayLanguage.japanese.text("Open the network overview", "打開路網全覽"), "路線網マップを開く")
        XCTAssertEqual(DisplayLanguage.japanese.text("Network overview", "路網全覽"), "路線網マップ")
    }
}
