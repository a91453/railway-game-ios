#if canImport(Glibc)
import Glibc
#elseif os(Android)
import Android
#else
import Foundation
#endif
@testable import GamePresentation
import XCTest

/// Decision 1103: `Map3DPortableMath` stays within a few ulp of the C
/// library everywhere, and gives exactly the values the model recipes rely
/// on at the special points.
final class Map3DPortableMathTests: XCTestCase {
    private func ulps(_ a: Float, _ b: Float) -> Float {
        abs(a - b) / max(b.ulp, Float.leastNormalMagnitude)
    }

    func testAtan2MatchesTheCLibraryWithinFourUlp() {
        var worst: Float = 0
        for i in -40...40 {
            for j in -40...40 {
                let y = Float(i) * 0.37, x = Float(j) * 0.29
                worst = max(worst, ulps(Map3DPortableMath.atan2(y, x), atan2f(y, x)))
            }
        }
        XCTAssertLessThanOrEqual(worst, 4)
    }

    func testAsinMatchesTheCLibraryWithinFourUlp() {
        var worst: Float = 0
        for i in -2000...2000 {
            let x = Float(i) / 2000
            worst = max(worst, ulps(Map3DPortableMath.asin(x), asinf(x)))
        }
        XCTAssertLessThanOrEqual(worst, 4)
    }

    func testSpecialPoints() {
        XCTAssertEqual(Map3DPortableMath.atan2(0, 0), 0)
        XCTAssertEqual(Map3DPortableMath.atan2(0, -1), .pi)
        XCTAssertEqual(Map3DPortableMath.atan2(1, 0), .pi / 2)
        XCTAssertEqual(Map3DPortableMath.atan2(-1, 0), -.pi / 2)
        XCTAssertEqual(Map3DPortableMath.asin(0), 0)
        XCTAssertEqual(Map3DPortableMath.asin(1), .pi / 2)
        XCTAssertEqual(Map3DPortableMath.asin(-1), -.pi / 2)
        XCTAssertEqual(Map3DPortableMath.asin(2), .pi / 2)
        // The four corner directions EMU3000's openings start from.
        for (y, x) in [(Float(-1), Float(-1)), (-1, 1), (1, 1), (1, -1)] {
            XCTAssertLessThanOrEqual(ulps(Map3DPortableMath.atan2(y, x), atan2f(y, x)), 1)
        }
    }
}
