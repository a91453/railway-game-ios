import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 528 on Hong Kong's map: the Airport Express and the
/// Disneyland Resort Line removed and bought again. Decision 1289
/// (following decisions 885 and 1067): the Tung Chung Line stays while
/// the Airport Express runs on its track (decision 1281, on in the game
/// since 1289; `HongKongCorridorBoughtAgainTests`), so it is not removed
/// here.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``RealLineBoughtAgainTests``
/// (CIOPT-19: that class took 595 s of tests, nearly all a part can hold
/// on a slow runner); its helper stays there.
@MainActor
final class RealLineBoughtAgainHongKongTests: XCTestCase {
    func testHongKongsAirportThreeAreBoughtAgain() throws {
        try RealLineBoughtAgainTests.boughtAgain(["hkmtr:AEL", "hkmtr:TCL", "hkmtr:DRL"], removing: ["hkmtr:AEL", "hkmtr:DRL"]) {
            try HongKongMapTests.hongKong()
        }
    }
}
