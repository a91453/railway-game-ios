import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1268: every real line on sale on the whole of Taiwan's map bought,
/// one after another in one world, on the real ground. Nightly and by
/// hand (`EVERY_LINE=1`, ci.yml's every-line jobs): it takes minutes. A
/// class of its own so a job can run it apart (`RealLineDualGroundTests`).
@MainActor
final class TaiwanEveryLineTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnTheRealGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: false, first: [], nightly: true)
    }
}

/// Decision 1268: every real line on sale on the whole of Taiwan's map bought,
/// one after another in one world, on flat ground (decision 198), where
/// every track starts level at 0 m. Nightly and by hand (`EVERY_LINE=1`,
/// ci.yml's every-line jobs); a class of its own.
@MainActor
final class TaiwanEveryLineFlatTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnFlatGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: true, first: [], nightly: true)
    }
}
