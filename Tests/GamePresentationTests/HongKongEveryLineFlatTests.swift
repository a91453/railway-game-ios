import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1268: every real line on sale on Hong Kong's map bought, one
/// after another in one world, on flat ground (decision 198), where every
/// track starts level at 0 m; a class of its own so the CI shards can
/// deal it apart (`RealLineDualGroundTests`).
@MainActor
final class HongKongEveryLineFlatTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnFlatGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .hongKong, flat: true, first: [])
    }
}
