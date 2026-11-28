import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 528 on Hong Kong's map: the Airport Express, the Tung Chung
/// Line and the Disneyland Resort Line removed and bought again.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``RealLineBoughtAgainTests``
/// (CIOPT-19: that class took 595 s of tests, nearly all a part can hold
/// on a slow runner); its helper stays there.
@MainActor
final class RealLineBoughtAgainHongKongTests: XCTestCase {
    func testHongKongsAirportThreeAreBoughtAgain() throws {
        try RealLineBoughtAgainTests.boughtAgain(["hkmtr:AEL", "hkmtr:TCL", "hkmtr:DRL"]) { try HongKongMapTests.hongKong() }
    }
}
