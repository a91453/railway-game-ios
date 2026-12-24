import XCTest
@testable import GamePresentation

/// Decision 1759: the ledger of the 3D map's model buffers.
final class Map3DModelBufferBudgetTests: XCTestCase {
    private let mb = Map3DModelBufferBudget.mebibyte

    func testBytesStayExactAcrossUploadReuseEvictionAndReupload() {
        var ledger = Map3DModelBufferLedger()
        ledger.recordUpload(.base(0), bytes: 3 * mb)
        ledger.recordUpload(.liveried(0), bytes: 4 * mb)
        ledger.recordUpload(.door(2), bytes: 1 * mb)
        XCTAssertEqual(ledger.bytes, 8 * mb)
        XCTAssertEqual(ledger.count, 3)

        // Drawing it again changes no bytes.
        XCTAssertTrue(ledger.touch(.base(0)))
        XCTAssertEqual(ledger.bytes, 8 * mb)

        // Made again for the same key: replaced, not added.
        ledger.recordUpload(.base(0), bytes: 5 * mb)
        XCTAssertEqual(ledger.bytes, 10 * mb)

        XCTAssertEqual(ledger.remove(.liveried(0)), 4 * mb)
        XCTAssertNil(ledger.remove(.liveried(0)))
        XCTAssertEqual(ledger.bytes, 6 * mb)

        // An evicted key is no longer tracked; touching it says so and the
        // caller makes it again.
        XCTAssertFalse(ledger.touch(.liveried(0)))
        ledger.recordUpload(.liveried(0), bytes: 4 * mb)
        XCTAssertEqual(ledger.bytes, 10 * mb)
        XCTAssertEqual(ledger.entries.values.reduce(0) { $0 + $1.bytes }, ledger.bytes)
    }

    func testTrimDropsLeastRecentlyDrawnFirst() {
        var ledger = Map3DModelBufferLedger()
        for index in 0..<4 {
            ledger.recordUpload(.base(index), bytes: 10 * mb)
            ledger.finishFrame()
        }
        // Frame 4: model 0 drawn again, so 1 is now the oldest.
        ledger.touch(.base(0))
        let gone = ledger.trim(toByteLimit: 25 * mb, preservingUsedSince: ledger.frame)
        XCTAssertEqual(gone, [.base(1), .base(2)])
        XCTAssertEqual(ledger.bytes, 20 * mb)
        XCTAssertTrue(ledger.contains(.base(0)))
        XCTAssertTrue(ledger.contains(.base(3)))
    }

    func testTrimNeverDropsWhatTheFrameDraws() {
        var ledger = Map3DModelBufferLedger()
        ledger.recordUpload(.base(0), bytes: 50 * mb)
        ledger.finishFrame()
        ledger.recordUpload(.base(1), bytes: 50 * mb)
        ledger.recordUpload(.door(1), bytes: 50 * mb)
        let gone = ledger.trim(toByteLimit: 10 * mb, preservingUsedSince: ledger.frame)
        XCTAssertEqual(gone, [.base(0)])
        // Still over the limit, but only this frame's buffers are left.
        XCTAssertEqual(ledger.bytes, 100 * mb)
        XCTAssertEqual(Set(ledger.entries.keys), [.base(1), .door(1)])

        let preserved = ledger.trim(toByteLimit: 0, preserving: [.door(1)])
        XCTAssertEqual(preserved, [.base(1)])
        XCTAssertEqual(ledger.bytes, 50 * mb)
        XCTAssertEqual(Set(ledger.entries.keys), [.door(1)])
    }

    func testTrimUnderTheLimitDropsNothing() {
        var ledger = Map3DModelBufferLedger()
        ledger.recordUpload(.base(0), bytes: 10 * mb)
        ledger.finishFrame()
        XCTAssertEqual(ledger.trim(toByteLimit: 10 * mb, preservingUsedSince: ledger.frame), [])
        XCTAssertEqual(ledger.bytes, 10 * mb)
    }

    func testTiesInOneFrameGoByKeySoTheSameUsesDropTheSame() {
        var ledger = Map3DModelBufferLedger()
        ledger.recordUpload(.door(0), bytes: mb)
        ledger.recordUpload(.liveried(5), bytes: mb)
        ledger.recordUpload(.base(9), bytes: mb)
        ledger.recordUpload(.base(2), bytes: mb)
        ledger.finishFrame()
        let gone = ledger.trim(toByteLimit: mb, preservingUsedSince: ledger.frame)
        XCTAssertEqual(gone, [.base(2), .base(9), .liveried(5)])
        XCTAssertEqual(Set(ledger.entries.keys), [.door(0)])
    }

    func testRegionSwitchPurgeDropsBaseAndLiveriedAndResetsBytes() {
        var ledger = Map3DModelBufferLedger()
        ledger.recordUpload(.base(0), bytes: 7 * mb)
        ledger.recordUpload(.liveried(0), bytes: 8 * mb)
        ledger.recordUpload(.door(0), bytes: 1 * mb)
        let gone = ledger.evictAll()
        XCTAssertEqual(gone, [.base(0), .liveried(0), .door(0)])
        XCTAssertEqual(ledger.bytes, 0)
        XCTAssertEqual(ledger.count, 0)

        // The new map makes what it draws.
        ledger.recordUpload(.base(0), bytes: 7 * mb)
        XCTAssertEqual(ledger.bytes, 7 * mb)
    }

    func testEvictUnusedKeepsOnlyTheNamedOnes() {
        var ledger = Map3DModelBufferLedger()
        ledger.recordUpload(.base(0), bytes: 2 * mb)
        ledger.recordUpload(.base(1), bytes: 3 * mb)
        ledger.recordUpload(.liveried(1), bytes: 4 * mb)
        let gone = ledger.evictUnused(keeping: [.base(1)])
        XCTAssertEqual(gone, [.base(0), .liveried(1)])
        XCTAssertEqual(ledger.bytes, 3 * mb)
    }

    func testMemoryWarningDropsBuffersNotDrawnRecently() {
        var ledger = Map3DModelBufferLedger()
        ledger.recordUpload(.base(0), bytes: 5 * mb)  // frame 0
        ledger.recordUpload(.liveried(3), bytes: 6 * mb)
        ledger.finishFrame()
        ledger.recordUpload(.base(1), bytes: 5 * mb)  // frame 1
        ledger.finishFrame()
        ledger.recordUpload(.door(1), bytes: 2 * mb)  // frame 2, being drawn
        let gone = ledger.evictUnused(usedBefore: ledger.frame - 1)
        XCTAssertEqual(gone, [.base(0), .liveried(3)])
        XCTAssertEqual(ledger.bytes, 7 * mb)
        XCTAssertEqual(Set(ledger.entries.keys), [.base(1), .door(1)])
    }

    func testBudgetGrowsWithTheDevicesMemory() {
        let tight = Map3DModelBufferBudget.byteLimit(for: .tight)
        let roomy = Map3DModelBufferBudget.byteLimit(for: .roomy)
        let ample = Map3DModelBufferBudget.byteLimit(for: .ample)
        XCTAssertEqual(tight, 160 * mb)
        XCTAssertLessThan(tight, roomy)
        XCTAssertLessThan(roomy, ample)
    }
}
