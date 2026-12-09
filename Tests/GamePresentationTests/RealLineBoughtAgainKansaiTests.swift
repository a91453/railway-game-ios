import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 528 on Kansai's map (decision 1262): each of its lines on sale
/// removed in its panel and bought again. A class of its own, as
/// ``RealLineBoughtAgainKyushuTests``.
@MainActor
final class RealLineBoughtAgainKansaiTests: XCTestCase {
    /// Each line is another system's, so each is sold, removed and bought
    /// again by itself.
    func testKansaisLinesAreBoughtAgain() throws {
        for id in KansaiRailwaysTests.onSale {
            try RealLineBoughtAgainTests.boughtAgain([id]) { try KansaiRailwaysTests.kansai() }
        }
    }
}
