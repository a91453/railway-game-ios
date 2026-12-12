import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 528 on Kansai's map (decision 1262): each of its lines on sale
/// removed in its panel and bought again. A class of its own, as
/// ``RealLineBoughtAgainKyushuTests``.
@MainActor
final class RealLineBoughtAgainKansaiTests: XCTestCase {
    /// Each standalone line on sale is sold, removed and bought again by
    /// itself; the bundled Sanyo + Tokaido Shinkansen (decision 1301) and
    /// Hanwa + Kansai Airport + Haruka (decision 1303) and Hanshin + Kintetsu (decision 1333) are tested in their
    /// dedicated suites because their lines share tracks across the bundle.
    func testKansaisLinesAreBoughtAgain() throws {
        let bundled: Set<String> = ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:R", "jrwest:S", "jrwest:HRK", "hanshin:HS", "hanshin:HSN", "kintetsu:A"]
        for id in KansaiRailwaysTests.onSale where !bundled.contains(id) {
            try RealLineBoughtAgainTests.boughtAgain([id]) { try KansaiRailwaysTests.kansai() }
        }
    }
}
