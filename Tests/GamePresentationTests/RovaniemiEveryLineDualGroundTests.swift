import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1268: every real line on sale on Rovaniemi's map bought, one
/// after another in one world, on the real ground; a class of its own
/// so the CI shards can deal it apart (`RealLineDualGroundTests`).
@MainActor
final class RovaniemiEveryLineTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnTheRealGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .rovaniemi, flat: false, first: [])
    }
}

/// Decision 1268: every real line on sale on Rovaniemi's map bought, one
/// after another in one world, on flat ground (decision 198), where every
/// track starts level at 0 m; a class of its own so the CI shards can
/// deal it apart (`RealLineDualGroundTests`).
@MainActor
final class RovaniemiEveryLineFlatTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnFlatGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .rovaniemi, flat: true, first: [])
    }
}
