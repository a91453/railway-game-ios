import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1139 (ROUTE-BLOCK-REASON): on a line's page, each leg no train
/// can drive, why in a sentence a player reads, and "Show me", which
/// closes the page and frames the place on the map.
@MainActor
final class LineBlockTextTests: XCTestCase {
    /// The screenshot scene: Line 1 of the demo run on to Harbour, which no
    /// track joins.
    func testTheBrokenLineSceneSaysWhy() throws {
        let world = ScreenshotScene.brokenLine.make(in: .traditionalChinese)
        let line = try XCTUnwrap(world.lines.first)
        let blocks = try XCTUnwrap(world.lineBlocks(line.id))
        XCTAssertEqual(blocks.map(\.reason), [.notJoined])
        let rows = world.lineBlockRows(line.id, in: .traditionalChinese)
        XCTAssertEqual(rows.count, 1)
        let row = try XCTUnwrap(rows.first)
        XCTAssertTrue(row.title.hasSuffix("→ 港口"), row.title)
        XCTAssertTrue(row.reason.contains("沒有軌道相連"), row.reason)
        let region = try XCTUnwrap(row.region)
        let harbour = try XCTUnwrap(world.station(id: line.stops[blocks[0].leg.to])?.location)
        XCTAssertTrue(Double(harbour.x) > region.minX && Double(harbour.x) < region.maxX, "the region holds Harbour")
        // The leg's header line, over the rows.
        XCTAssertEqual(world.lineJourneyTexts(line.id, in: .traditionalChinese).blocks, rows)

        // Every other line of the demo runs.
        for other in world.lines.dropFirst() {
            XCTAssertEqual(world.lineBlockRows(other.id, in: .traditionalChinese), [], other.name)
        }
    }

    func testShowMeClosesThePageOnThePlace() throws {
        let session = GameSession(world: ScreenshotScene.brokenLine.make(in: .english), language: .english)
        let line = try XCTUnwrap(session.world.lines.first)
        session.openLine(line.id)
        XCTAssertEqual(session.openedLineID, line.id)
        let row = try XCTUnwrap(session.world.lineBlockRows(line.id, in: .english).first)
        let before = session.world
        session.showLineBlock(row)
        XCTAssertNil(session.openedLineID)
        XCTAssertEqual(session.cameraRequest?.region, row.region)
        XCTAssertEqual(session.world, before, "Show me changes nothing in the world")
        XCTAssertEqual(session.lineBlockShowTitle, "Show me")
    }

    /// Each reason in each language says what to do, and the Japanese is
    /// the game's own, not the English left over.
    func testEveryReasonReadsInEachLanguage() {
        let reasons: [LineBlockReason] = [
            .noPlatform(StationID(rawValue: 7)), .notJoined, .closedTrack(.edge(3)),
            .throughDepot(StationID(rawValue: 8)), .platformDoesNotLeadOn, .turnsRoundWithoutTrafficControl,
            .facesTheOtherWay, .other,
        ]
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            var seen = Set<String>()
            for reason in reasons {
                let text = GameWorld.blockReasonText(reason, from: "A", to: "B", in: language) { $0.rawValue == 7 ? "D" : "Yard" }
                XCTAssertFalse(text.isEmpty)
                XCTAssertTrue(seen.insert(text).inserted, "\(reason) reads as another reason in \(language)")
                if language == .japanese {
                    let english = GameWorld.blockReasonText(reason, from: "A", to: "B", in: .english) { $0.rawValue == 7 ? "D" : "Yard" }
                    XCTAssertNotEqual(text, english, "\(reason) has no Japanese")
                }
            }
        }
    }
}
