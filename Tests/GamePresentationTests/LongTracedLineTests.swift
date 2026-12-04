import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1050 (a player's report of 2026-11-29: a line from 潮州 grown
/// to 23 stops vanished from the map): the West Coast and Pingtung lines
/// traced station to station from 潮州 to 臺南 with the network tool, a
/// platform at each station, and a line growing a station at a time, as the
/// player built theirs. At 臺南, the 29th, trains coming in to 保安 have no
/// way on to 臺南: the whole round trip cannot be driven. The map still
/// draws the line, and its page says which leg it is.
@MainActor
final class LongTracedLineTests: XCTestCase {
    private let reach: Int64 = 24 * WorldCoordinate.unitsPerMetre
    /// In the order the player might tap them: 保安 before 仁德, which lies
    /// between 中洲 and 保安, so tracing 中洲 to 保安 already lays track past
    /// 仁德, and 仁德 to 臺南 is traced afresh.
    private let names = [
        "潮州", "竹田", "西勢", "麟洛", "歸來", "屏東", "六塊厝", "九曲堂", "後庄", "鳳山", "正義", "科工館", "民族", "高雄", "三塊厝",
        "鼓山", "美術館", "內惟", "左營(舊城)", "新左營", "楠梓", "橋頭", "岡山", "路竹", "大湖", "中洲", "保安", "仁德", "臺南",
    ]

    func testALineALegOfWhichCannotBeDrivenIsStillDrawnAndSaysWhichLeg() throws {
        let stations = try names.map { try BundledRealData.station($0, in: "tra_sched") }
        let anchor = try XCTUnwrap(BundledRealData.station("新左營", in: "tra_sched").anchor)
        let world = GameWorld.newGame(anchor: anchor, bounds: try WorldBounds(width: 1 << 23, height: 1 << 23), balance: Money(100_000_000_000))
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.selectTool(.network)
        session.networkTracesRealRailway = true
        session.networkBuildsDouble = true
        let points = try stations.map { try BundledRealData.point($0.coordinate, in: world) }
        for i in 1..<points.count {
            session.setNetworkMode(.build)
            session.tapNetwork(at: points[i - 1], reach: reach)
            session.tapNetwork(at: points[i], reach: reach)
            session.buildNetworkTrack()
            session.clearNetworkDraft()
        }
        var ids: [StationID] = []
        for (i, point) in points.enumerated() {
            session.setNetworkMode(.platform)
            session.platformStationID = nil
            session.tapNetwork(at: point, reach: reach)
            session.stationName = names[i]
            let before = Set(session.world.stations.map(\.id))
            session.addNetworkPlatform()
            ids.append(try XCTUnwrap(Set(session.world.stations.map(\.id)).subtracting(before).first, "\(names[i]): \(session.message?.text ?? "")"))
        }
        var built = session.world
        let line = try built.createLine(named: "新自強", stops: [ids[0], ids[1]]).id
        let player = GameSession(world: built, language: .traditionalChinese)
        player.railways = session.railways
        player.selectLine(line)
        for id in ids.dropFirst(2).dropLast() {
            player.addStationToSelectedLine(id)
            XCTAssertNotNil(player.world.lineJourney(line), player.message?.text ?? "")
        }
        XCTAssertNil(player.world.lineBrokenLegsText(line, in: .traditionalChinese))
        player.addStationToSelectedLine(ids[ids.count - 1])
        let stops = try XCTUnwrap(player.world.line(id: line)).stops
        XCTAssertEqual(stops.count, 29)
        XCTAssertEqual(stops.last, ids.last)

        // The whole round trip cannot be driven, but the map draws the line.
        XCTAssertNil(player.world.lineJourney(line))
        XCTAssertTrue(LineMap(world: player.world).stretches.contains { $0.line == line })
        let parts = try XCTUnwrap(player.world.lineDrivenParts(line))
        let broken = parts.broken.map { "\(player.world.station(id: stops[$0.from])?.name ?? "?")→\(player.world.station(id: stops[$0.to])?.name ?? "?")" }
        XCTAssertEqual(broken, ["保安→臺南"])
        XCTAssertEqual(
            player.world.lineJourneyText(line, in: .traditionalChinese),
            "列車開不過去：保安 → 臺南。地圖上先畫出其餘的段。"
        )
        XCTAssertEqual(
            player.world.lineJourneyText(line, in: .japanese),
            "列車が保安 → 臺南を通れません。地図には残りの区間を表示しています。"
        )
        // Decision 1139: and why, under it, with the place to show.
        let rows = player.world.lineBlockRows(line, in: .traditionalChinese)
        XCTAssertEqual(rows.map(\.title), ["保安 → 臺南"])
        XCTAssertNotNil(rows.first?.region)
        XCTAssertEqual(player.world.lineBlocks(line)?.map(\.reason), [.platformDoesNotLeadOn])
    }
}
