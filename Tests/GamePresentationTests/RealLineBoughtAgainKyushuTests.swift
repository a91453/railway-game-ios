import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 528 on Fukuoka's map: the Kyushu Shinkansen's group removed
/// and bought again.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``RealLineBoughtAgainTests``
/// (CIOPT-19: that class took 595 s of tests, nearly all a part can hold
/// on a slow runner); its helper stays there.
@MainActor
final class RealLineBoughtAgainKyushuTests: XCTestCase {
    /// SHINKANSEN-SALE (decision 975): the Kyushu Shinkansen, removed and
    /// bought again: its viaduct, its deep tunnels and its depot past
    /// Kumamoto where the first purchase stood them. Since decision 1030
    /// a new game buys it with Kumamoto to Shin-Minamata, which shares
    /// Kumamoto, so the two are the group (and cost more than the map's
    /// opening money).
    func testTheKyushuShinkansenIsBoughtAgain() throws {
        try RealLineBoughtAgainTests.boughtAgain([KyushuShinkansenTests.id, KyushuShinkansenSouthTests.id]) {
            try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        }
    }
}
