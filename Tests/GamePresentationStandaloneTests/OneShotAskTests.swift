import GamePresentation
import XCTest

/// Decision 2569: tapping "Use my location" again while it looks is not a
/// failure.
final class OneShotAskTests: XCTestCase {
    func testASecondTapJoinsTheFirstAndGetsItsAnswer() {
        var ask = OneShotAsk<String>()
        XCTAssertFalse(ask.isUnderWay)
        XCTAssertEqual(ask.join("first"), 1)
        XCTAssertNil(ask.join("second"), "no new ask, and no answer yet")
        XCTAssertTrue(ask.isUnderWay)
        XCTAssertEqual(ask.finish(), ["first", "second"])
        XCTAssertFalse(ask.isUnderWay)
    }

    func testEachWaiterIsAnsweredOnce() {
        var ask = OneShotAsk<String>()
        XCTAssertEqual(ask.finish(), [], "nobody asked")
        _ = ask.join("first")
        XCTAssertEqual(ask.finish(), ["first"])
        XCTAssertEqual(ask.finish(), [], "a fix after the time-out answers nobody")
    }

    func testALateTimeOutLeavesTheNextAskAlone() throws {
        var ask = OneShotAsk<String>()
        let first = try XCTUnwrap(ask.join("first"))
        XCTAssertTrue(ask.isUnderWay(first))
        _ = ask.finish()
        XCTAssertFalse(ask.isUnderWay(first))
        let second = try XCTUnwrap(ask.join("second"))
        XCTAssertFalse(ask.isUnderWay(first), "the first ask's time-out")
        XCTAssertTrue(ask.isUnderWay(second))
    }

    /// The system tells the permission when the manager is made and when
    /// the player answers: the fix is asked for once all the same.
    func testTheFixIsAskedForOnceAnAsk() {
        var ask = OneShotAsk<String>()
        XCTAssertFalse(ask.startFix(), "nobody asked")
        _ = ask.join("first")
        XCTAssertTrue(ask.startFix())
        XCTAssertFalse(ask.startFix())
        _ = ask.join("second")
        XCTAssertFalse(ask.startFix(), "a tap that joins asks for nothing new")
        _ = ask.finish()
        _ = ask.join("third")
        XCTAssertTrue(ask.startFix())
    }
}
