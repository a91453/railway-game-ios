import Foundation
import XCTest
@testable import GamePresentation

/// Map3D phone performance, step 3: the street furniture of every chunk
/// drawn in full in one draw a model (``Map3DPropBatch``).
final class Map3DPropBatchTests: XCTestCase {
    typealias Run = Map3DPropBatch.Run

    func testOneDrawAModelAcrossChunks() {
        // Two chunks, each with a bench (7) and a lamp (3); the second also
        // a bin (9).
        let batch = Map3DPropBatch([
            Run(source: 0, model: 3, first: 0, count: 4), Run(source: 0, model: 7, first: 4, count: 2),
            Run(source: 1, model: 3, first: 0, count: 5), Run(source: 1, model: 7, first: 5, count: 1),
            Run(source: 1, model: 9, first: 6, count: 3),
        ])
        XCTAssertEqual(batch.draws, [
            .init(model: 3, first: 0, count: 9), .init(model: 7, first: 9, count: 3), .init(model: 9, first: 12, count: 3),
        ])
        XCTAssertEqual(batch.instanceCount, 15)
        XCTAssertEqual(batch.pieces, [
            .init(source: 0, first: 0, count: 4), .init(source: 1, first: 0, count: 5),
            // The second chunk's bench and bin follow each other in its
            // buffer, so they are copied as one piece.
            .init(source: 0, first: 4, count: 2), .init(source: 1, first: 5, count: 4),
        ])
    }

    /// A signal's groups each show their own model: a group whose light
    /// is red and one whose light is green are two draws, and two groups
    /// showing the same light next to each other in a chunk's buffer are
    /// copied as one piece.
    func testSignalGroupsFollowTheModelTheyShow() {
        let batch = Map3DPropBatch([
            Run(source: 0, model: 20, first: 0, count: 2), Run(source: 0, model: 21, first: 2, count: 2),
            Run(source: 0, model: 20, first: 4, count: 1), Run(source: 2, model: 20, first: 0, count: 3),
        ])
        XCTAssertEqual(batch.draws, [.init(model: 20, first: 0, count: 6), .init(model: 21, first: 6, count: 2)])
        XCTAssertEqual(batch.pieces, [
            .init(source: 0, first: 0, count: 2), .init(source: 0, first: 4, count: 1),
            .init(source: 2, first: 0, count: 3), .init(source: 0, first: 2, count: 2),
        ])
        let contiguous = Map3DPropBatch([Run(source: 0, model: 20, first: 0, count: 2), Run(source: 0, model: 20, first: 2, count: 2)])
        XCTAssertEqual(contiguous.pieces, [.init(source: 0, first: 0, count: 4)])
        XCTAssertEqual(contiguous.draws, [.init(model: 20, first: 0, count: 4)])
    }

    /// Every instance is drawn once: the pieces copy as many instances as
    /// the runs hold, and the draws cover the merged buffer end to end.
    func testEveryInstanceOnce() {
        var runs: [Run] = []
        for source in 0..<12 {
            var first = 0
            for model in [1, 4, 4, 6, 9].shuffled() {
                let count = (source * 7 + model * 3) % 5
                runs.append(Run(source: source, model: model, first: first, count: count))
                first += count
            }
        }
        let batch = Map3DPropBatch(runs)
        let total = runs.reduce(0) { $0 + $1.count }
        XCTAssertEqual(batch.instanceCount, total)
        XCTAssertEqual(batch.pieces.reduce(0) { $0 + $1.count }, total)
        var at = 0
        for draw in batch.draws {
            XCTAssertEqual(draw.first, at)
            XCTAssertGreaterThan(draw.count, 0)
            at += draw.count
        }
        XCTAssertEqual(at, total)
        XCTAssertEqual(Set(batch.draws.map(\.model)).count, batch.draws.count)
        XCTAssertTrue(Map3DPropBatch([]).draws.isEmpty)
    }
}
