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
    /// SHINKANSEN-SALE (decision 975) & decision 1082
    /// (KYUSHU-SHINKANSEN-KAGOSHIMA): the unified 12-station Kyushu Shinkansen,
    /// removed and bought again: its viaduct, deep tunnels, ground Sendai
    /// stretch, and Tomiai and Sendai depots where the first purchase stood
    /// them.
    func testTheKyushuShinkansenIsBoughtAgain() throws {
        try RealLineBoughtAgainTests.boughtAgain([KyushuShinkansenTests.id]) {
            try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        }
    }
}
