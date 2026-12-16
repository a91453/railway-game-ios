@testable import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class CircularLineTests: XCTestCase {
    func testShisizhangDepot() throws {
        try MetroDepotChecks.buy(
            "trtc:Y", names: ["環狀線", "Circular Line", "環状線"],
            stock: "circular610", stockNames: ["環狀線列車", "Circular Line train", "環状線車両"], type: .b, cars: 4,
            overnight: ["大坪林": 15], yards: [("十四張機廠", "大坪林", 24.9842145, 121.5304955)]
        )
    }

    func testInterchanges() throws {
        try MetroDepotChecks.interchanges("trtc:Y", "ntalrt:K", "tymc:A", shared: "十四張")
    }

    func testTwoDays() throws {
        for rules in [NewGameRules.simple, .realistic] {
            try RealLineAcquisitionTests.buyAndRunRealDay("trtc:Y", type: .b, tier: .metro, rules: rules, checkFirstDay: true)
        }
    }
}
