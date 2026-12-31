import Foundation
import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class MapPackBoundaryAndNightSkipTests: XCTestCase {
    func testStopCancelsPendingSkipAndDiscardsResult() async throws {
        let session = GameSession(world: GameWorld.newGame(), language: .traditionalChinese)
        session.nightSkipMemo = nil
        session.lookAgainForNightSkip()
        let offer = try XCTUnwrap(session.nightSkipLookAhead)
        session.skipToMorning()
        XCTAssertTrue(offer.isCancelled)
        let request = try XCTUnwrap(session.nightSkipLookAhead)
        XCTAssertNotNil(session.skipToMorningRequested)
        session.stopGameLoop()
        XCTAssertTrue(request.isCancelled)
        XCTAssertNil(session.skipToMorningRequested)
        await offer.value
        await request.value
        XCTAssertNil(session.nightSkipLookAhead)
        XCTAssertNil(session.nightSkipMemo)
        session.lookAgainForNightSkip()
        let retry = try XCTUnwrap(session.nightSkipLookAhead)
        await retry.value
        XCTAssertEqual(session.nightSkipMemo?.revision, session.commandRevision)
    }

    func testInvalidBatchesPreserveReadBlocksAndAllowRetry() throws {
        var world = GameWorld.newWholeTaiwanGame()
        let old = LandBlock(row: 0, column: 0)
        let next = LandBlock(row: 0, column: 1)
        try world.expandLand([old], cells: [])
        for blocks in [[old], [next, next], [LandBlock(row: -1, column: 0)]] {
            XCTAssertFalse(world.applyMapPackBatch { try $0.expandLand(blocks, cells: []) })
        }
        let cell = LandCell(row: 0, column: 16, use: .residential, residents: 100, jobs: 0)
        XCTAssertFalse(world.applyMapPackBatch {
            try $0.expandLand([next], cells: [cell], water: [CellPosition(row: 0, column: 16)])
        })
        let price = LandLocation(row: 0, column: 4, factor: 1000)
        XCTAssertFalse(world.applyMapPackBatch {
            try $0.expandLand([next], cells: [cell])
            try $0.setLandLocations([price, price])
        })
        XCTAssertEqual(world.landBlocks, [old])
        XCTAssertTrue(world.applyMapPackBatch {
            try $0.expandLand([next], cells: [cell])
            try $0.setLandLocations([price])
        })
        XCTAssertEqual(world.landBlocks, [old, next])
    }

    func testPackLoadersDoNotTrapOnRejectedBatches() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        for name in ["WholeTaiwan", "RealRoadCells", "OverseasStartLand", "RealWorldExpansion"] {
            let file = root.appendingPathComponent("Sources/GamePresentation/\(name).swift")
            let source = try String(contentsOf: file, encoding: .utf8)
            // Taiwan's fixed geographic constants precede the downloadable land loader.
            let start = try XCTUnwrap(source.range(of: name == "WholeTaiwan" ? "func readLand(" : "import "))
            let loader = source[start.lowerBound...]
            XCTAssertTrue(loader.contains("applyMapPackBatch"), name)
            XCTAssertFalse(loader.contains("preconditionFailure("), name)
        }
    }
}
