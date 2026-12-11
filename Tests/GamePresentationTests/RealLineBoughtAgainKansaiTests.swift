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
    /// itself; the bundled Sanyo + Tokaido Shinkansen (decision 1301) are
    /// tested in ``KansaiShinkansenThroughTests`` because their through
    /// service runs across both lines' tracks.
    func testKansaisLinesAreBoughtAgain() throws {
        let bundled: Set<String> = ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK"]
        for id in KansaiRailwaysTests.onSale where !bundled.contains(id) {
            try RealLineBoughtAgainTests.boughtAgain([id]) { try KansaiRailwaysTests.kansai() }
        }
    }
}
