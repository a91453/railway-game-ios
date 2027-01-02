import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1451: `BAErrorDomain (100)` (a download already scheduled with
/// the system) is told apart from a failure, directly or wrapped.
final class MapPackErrorClassifierTests: XCTestCase {
    private func error(_ domain: String, _ code: Int, _ userInfo: [String: Any] = [:]) -> NSError {
        NSError(domain: domain, code: code, userInfo: userInfo)
    }

    func testTheDomainAndCodeAlone() {
        XCTAssertTrue(MapPackErrorClassifier.isAlreadyScheduled(domain: "BAErrorDomain", code: 100))
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(domain: "BAErrorDomain", code: 101))
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(domain: "BAErrorDomain", code: 0))
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(domain: "NSCocoaErrorDomain", code: 100))
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(domain: "ASDErrorDomain", code: 100))
    }

    func testADirectError() {
        XCTAssertTrue(MapPackErrorClassifier.isAlreadyScheduled(error("BAErrorDomain", 100)))
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(error("BAErrorDomain", 102)))
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(error("AMSErrorDomain", -88404)))
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(CancellationError()))
    }

    func testAnErrorWrappedOnceOrDeeper() {
        let scheduled = error("BAErrorDomain", 100)
        let once = error("NSCocoaErrorDomain", 4097, [NSUnderlyingErrorKey: scheduled])
        XCTAssertTrue(MapPackErrorClassifier.isAlreadyScheduled(once))
        let twice = error("ASDErrorDomain", 507, [NSUnderlyingErrorKey: once])
        XCTAssertTrue(MapPackErrorClassifier.isAlreadyScheduled(twice))
        // Another error wrapped is not.
        let other = error("NSCocoaErrorDomain", 4097, [NSUnderlyingErrorKey: error("AMSErrorDomain", -88404)])
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(other))
        // Nor a code 100 of another domain wrapped in the asset packs' one.
        let elsewhere = error("BAErrorDomain", 1, [NSUnderlyingErrorKey: error("NSPOSIXErrorDomain", 100)])
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(elsewhere))
    }

    func testOneOfSeveralUnderlyingErrors() {
        let several = error("NSCocoaErrorDomain", 1, [
            MapPackErrorClassifier.multipleUnderlyingErrorsKey: [error("NSURLErrorDomain", -1009), error("BAErrorDomain", 100)],
        ])
        XCTAssertTrue(MapPackErrorClassifier.isAlreadyScheduled(several))
        let none = error("NSCocoaErrorDomain", 1, [
            MapPackErrorClassifier.multipleUnderlyingErrorsKey: [error("NSURLErrorDomain", -1009)],
        ])
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(none))
    }

    /// Decision 2613: a full disk, however it is said.
    func testAFullDisk() {
        struct Said: Error, CustomStringConvertible { let description: String }
        let posix = error("NSPOSIXErrorDomain", 28)
        XCTAssertTrue(MapPackErrorClassifier.isDiskFull(posix))
        XCTAssertTrue(MapPackErrorClassifier.isDiskFull(error("NSCocoaErrorDomain", 640)))
        XCTAssertTrue(MapPackErrorClassifier.isDiskFull(error("NSCocoaErrorDomain", 512, [NSUnderlyingErrorKey: posix])))
        XCTAssertTrue(MapPackErrorClassifier.isDiskFull(Said(description: "descriptor: Error Domain=NSPOSIXErrorDomain Code=28 \"x\"")))
        XCTAssertFalse(MapPackErrorClassifier.isDiskFull(error("NSCocoaErrorDomain", 513)))
        XCTAssertFalse(MapPackErrorClassifier.isDiskFull(error("NSCocoaErrorDomain", 28)))
        XCTAssertFalse(MapPackErrorClassifier.isDiskFull(Said(description: "copied 640 of 700 B")))
    }

    func testAChainTooDeepIsNotFollowedForEver() {
        var chain = error("BAErrorDomain", 100)
        for depth in 0..<20 { chain = error("Wrapper", depth, [NSUnderlyingErrorKey: chain]) }
        XCTAssertFalse(MapPackErrorClassifier.isAlreadyScheduled(chain), "followed at most \(MapPackErrorClassifier.deepest) deep")
        var near = error("BAErrorDomain", 100)
        for depth in 0..<MapPackErrorClassifier.deepest { near = error("Wrapper", depth, [NSUnderlyingErrorKey: near]) }
        XCTAssertTrue(MapPackErrorClassifier.isAlreadyScheduled(near))
    }
}
