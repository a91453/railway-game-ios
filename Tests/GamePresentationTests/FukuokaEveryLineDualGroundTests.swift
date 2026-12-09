import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1268: every real line on sale on Fukuoka's map (Kyushu) bought,
/// one after another in one world, on the real ground. Nightly and by
/// hand (`EVERY_LINE=1`, ci.yml's every-line jobs): it takes minutes. A
/// class of its own so a job can run it apart (`RealLineDualGroundTests`).
@MainActor
final class FukuokaEveryLineTests: XCTestCase {
    /// The Kyushu and Sanyo Shinkansen first, then Kumamoto's trams:
    /// Build 166 refused Line A at Tasakibashi after the Kyushu
    /// Shinkansen had read in the land round Kumamoto (decision 1268).
    static let first = ["kyushushinkansen:KS", "sanyoshinkansen:SY", "kumamotocity:A", "kumamotocity:B"]

    func testEveryLineOnSaleIsBoughtOnTheRealGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .fukuoka, flat: false, first: FukuokaEveryLineTests.first, nightly: true)
    }
}

/// Decision 1268: every real line on sale on Fukuoka's map (Kyushu) bought,
/// one after another in one world, on flat ground (decision 198), where
/// every track starts level at 0 m. Nightly and by hand (`EVERY_LINE=1`,
/// ci.yml's every-line jobs); a class of its own.
@MainActor
final class FukuokaEveryLineFlatTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnFlatGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .fukuoka, flat: true, first: FukuokaEveryLineTests.first, nightly: true)
    }
}
