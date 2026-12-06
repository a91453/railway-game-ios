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

    private final class FakeBuffer {
        let id: Int
        let bytes: Int
        init(id: Int, bytes: Int) {
            self.id = id
            self.bytes = bytes
        }
    }

    /// Decision 1212: three-slot ring cache skips allocations and `copyMemory`
    /// during steady frames and writes only the current slot on signal changes.
    func testRingCacheSkipsAllocAndCopyInSteadyStateAndUpdatesOnlyCurrentSlotOnSignalChange() {
        var ring = Map3DFrameBuffers<FakeBuffer>()
        var cache = Map3DPropBatch.RingCache<Int>()
        var nextID = 0
        var copyCount = 0
        let stride = MemoryLayout<Map3DPackedInstance>.stride

        func runFrame(runs: [Run], sources: [Int]) -> Int? {
            ring.advance()
            guard let slot = ring.current else {
                XCTFail("Expected active ring slot")
                return nil
            }
            guard let batch = cache.batch(for: runs, sourceIDs: sources, slot: slot),
                  let buffer = ring.buffer(.propBatch, bytes: batch.instanceCount * stride, make: { bytes in
                      nextID += 1
                      return FakeBuffer(id: nextID, bytes: bytes)
                  })
            else {
                cache.clear(slot: slot)
                return nil
            }
            let generation = ring.generation(.propBatch)
            if cache.needsCopy(slot: slot, runs: runs, sourceIDs: sources, generation: generation) {
                copyCount += 1
                cache.record(slot: slot, runs: runs, sourceIDs: sources, batch: batch, generation: generation)
            }
            return buffer.id
        }

        let greenRuns = [
            Run(source: 0, model: 3, first: 0, count: 4),
            Run(source: 0, model: 20, first: 4, count: 2),
            Run(source: 1, model: 3, first: 0, count: 5),
        ]
        let amberRuns = [
            Run(source: 0, model: 3, first: 0, count: 4),
            Run(source: 0, model: 21, first: 4, count: 2),
            Run(source: 1, model: 3, first: 0, count: 5),
        ]

        // Warm-up: 3 ring slots allocate 3 buffers and copy 3 times.
        var warmupIDs: [Int] = []
        for _ in 0..<3 {
            warmupIDs.append(runFrame(runs: greenRuns, sources: [100, 101])!)
        }
        XCTAssertEqual(Set(warmupIDs).count, 3)
        XCTAssertEqual(ring.madeCount, 3)
        XCTAssertEqual(copyCount, 3)

        // Steady frames: zero allocations and zero copies.
        for _ in 0..<15 {
            _ = runFrame(runs: greenRuns, sources: [100, 101])
        }
        XCTAssertEqual(ring.madeCount, 3)
        XCTAssertEqual(copyCount, 3)

        // Signal changes to amber: zero new buffer allocations, only current slot copies per frame.
        _ = runFrame(runs: amberRuns, sources: [100, 101])
        XCTAssertEqual(ring.madeCount, 3)
        XCTAssertEqual(copyCount, 4)
        XCTAssertEqual(cache.entry(at: 0)?.runs, amberRuns)
        XCTAssertEqual(cache.entry(at: 1)?.runs, greenRuns)
        XCTAssertEqual(cache.entry(at: 2)?.runs, greenRuns)

        _ = runFrame(runs: amberRuns, sources: [100, 101])
        _ = runFrame(runs: amberRuns, sources: [100, 101])
        XCTAssertEqual(ring.madeCount, 3)
        XCTAssertEqual(copyCount, 6)

        // Amber steady state: zero copies again.
        for _ in 0..<6 {
            _ = runFrame(runs: amberRuns, sources: [100, 101])
        }
        XCTAssertEqual(ring.madeCount, 3)
        XCTAssertEqual(copyCount, 6)

        // Memory warning releases ring buffers: next 3 frames reallocate & recopy cleanly.
        ring.release()
        cache.release()
        for _ in 0..<3 {
            _ = runFrame(runs: amberRuns, sources: [100, 101])
        }
        XCTAssertEqual(ring.madeCount, 6)
        XCTAssertEqual(copyCount, 9)
    }

    func testFarBoxMainAndShadowBatchPlans() {
        let levels = [
            Map3DFarDetail.Counts(base: 10, far: 20, boxes: 8, boxTriangles: 80, shadows: 0),
            Map3DFarDetail.Counts(base: 10, far: 12, boxes: 3, boxTriangles: 30, shadows: 0),
        ]
        let slices: [Map3DFarBoxBatch.ChunkSlice] = [
            .init(source: 0, detailed: true, share: .whole, farLevels: levels, hasBoxes: true),
            .init(source: 1, detailed: false, share: .whole, farLevels: levels, hasBoxes: true, seen: false, reveal: 1),
            .init(source: 2, detailed: false, share: .simplified, farLevels: levels, hasBoxes: true, seen: true, reveal: 0.4),
            .init(source: 3, detailed: false, share: .whole, farLevels: levels, hasBoxes: true, seen: false, reveal: 0.5),
            .init(source: 4, detailed: false, share: .ground, farLevels: levels, hasBoxes: true, seen: false, reveal: 1),
            .init(source: 5, detailed: false, share: .whole, farLevels: levels, hasBoxes: false, seen: false, reveal: 1),
        ]

        let main = Map3DFarBoxBatch.mainPlan(from: slices, farLevel: 0, allowsReveal: true)
        XCTAssertEqual(main.solid.pieces, [.init(source: 1, count: 8)])
        XCTAssertEqual(main.solid.instanceCount, 8)
        XCTAssertEqual(main.solid.triangleCount, 80)
        XCTAssertEqual(main.seeThrough.pieces, [.init(source: 2, count: 8)])
        XCTAssertEqual(main.seeThrough.instanceCount, 8)
        XCTAssertEqual(main.seeThrough.triangleCount, 80)
        XCTAssertEqual(main.revealing.map(\.source), [3])

        let noRevealMain = Map3DFarBoxBatch.mainPlan(from: slices, farLevel: 1, allowsReveal: false)
        XCTAssertEqual(noRevealMain.solid.pieces, [.init(source: 1, count: 3), .init(source: 3, count: 3)])
        XCTAssertEqual(noRevealMain.solid.instanceCount, 6)
        XCTAssertEqual(noRevealMain.solid.triangleCount, 60)
        XCTAssertTrue(noRevealMain.revealing.isEmpty)

        let shadow = Map3DFarBoxBatch.shadowGroup(from: slices, sunLevel: 1)
        XCTAssertEqual(shadow.pieces, [.init(source: 1, count: 3), .init(source: 2, count: 3), .init(source: 3, count: 3)])
        XCTAssertEqual(shadow.instanceCount, 9)
        XCTAssertEqual(shadow.triangleCount, 90)
        XCTAssertEqual(shadow.byteCount, 9 * MemoryLayout<Map3DBoxInstance>.stride)
    }

    func testSignBatchMergesDetailedChunkSigns() {
        let plan = Map3DSignBatch.Plan([
            .init(source: 0, count: 12),
            .init(source: 1, count: 0),
            .init(source: 2, count: 7),
        ])
        XCTAssertEqual(plan.pieces, [.init(source: 0, count: 12), .init(source: 2, count: 7)])
        XCTAssertEqual(plan.instanceCount, 19)
        XCTAssertEqual(plan.triangleCount, 38)
        XCTAssertEqual(plan.byteCount, 19 * 64)
        XCTAssertTrue(Map3DSignBatch.Plan([]).isEmpty)
    }
}
