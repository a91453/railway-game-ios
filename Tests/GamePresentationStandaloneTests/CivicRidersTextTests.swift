import GameCore
@testable import GamePresentation
import XCTest

/// Decision 533: the station panel's row for the riders a school or a
/// hospital of the company's brings.
final class CivicRidersTextTests: XCTestCase {
    func testTheRowSaysWhoComesAndWhen() {
        let school = CivicRiders(kind: .school, riders: 1_250)
        XCTAssertEqual(school.text(in: .english), "School · about 1,250 students ride here today, in the morning and home after school")
        XCTAssertEqual(school.text(in: .traditionalChinese), "學校 · 今天約 1,250 名學生搭車來，早上到校、放學回家")
        let hospital = CivicRiders(kind: .hospital, riders: 1)
        XCTAssertEqual(hospital.text(in: .english), "Hospital · about 1 patient or visitor rides here today and home again")
        XCTAssertEqual(hospital.text(in: .traditionalChinese), "醫院 · 今天約 1 位看病、探病的旅客搭車來回")
    }

    /// Decision 1104: a venue's row says who comes and when, in both
    /// languages, one and many.
    func testAVenuesRowSaysWhoComesAndWhen() {
        let market = CivicRiders(kind: .morningMarket, riders: 240)
        XCTAssertEqual(market.text(in: .english), "Morning market · about 240 shoppers ride here today, at dawn and home before ten")
        XCTAssertEqual(market.text(in: .traditionalChinese), "早市 · 今天約 240 人搭車來買菜，清晨到、十點前回家")
        let arena = CivicRiders(kind: .sportsArena, riders: 1)
        XCTAssertEqual(arena.text(in: .english), "Sports arena · about 1 fan rides here today, all home at once when the game ends")
        XCTAssertEqual(arena.text(in: .traditionalChinese), "體育館 · 今天約 1 位球迷搭車來，散場時一起回家")
        for kind in PlacedBuildingKind.allCases where kind.isVenue {
            let text = CivicRiders(kind: kind, riders: 2).text(in: .traditionalChinese)
            XCTAssertTrue(text.hasPrefix(kind.title(in: .traditionalChinese) + " · "), text)
        }
    }
}
